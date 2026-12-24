# Install or update the packages in a list, inside a container.
#
#   library.R <list> <minutes> [rebuild]
#
# No new packages are started once the minutes are used up. What is missing
# then is installed the next day.
args <- commandArgs(trailingOnly = TRUE)
want <- readLines(args[1L])
stop_at <- Sys.time() + 60 * as.numeric(args[2L])
rebuild <- "rebuild" %in% args

lib <- "/build/CRAN/Library"
dir.create(lib, showWarnings = FALSE, recursive = TRUE)
unlink(Sys.glob(file.path(lib, "00LOCK*")), recursive = TRUE)
.libPaths(lib)
options(timeout = 600, Ncpus = parallel::detectCores())
utils::setRepositories(FALSE, 1:4)
repos <- getOption("repos")
repos["CRAN"] <- "https://cloud.r-project.org"
options(repos = repos, available_packages_filters =
    c("R_version", "OS_type", "subarch", "CRAN", "duplicates"))

available <- available.packages()
have <- function() rownames(installed.packages(lib, noCache = TRUE))
old <- old.packages(lib, available = available)
todo <- if (rebuild) union(want, have()) else union(setdiff(want, have()), rownames(old))
todo <- intersect(todo, rownames(available))
cat(sprintf("%d packages installed, %d to install or update\n", length(have()), length(todo)))

# Packages that others need come first, so a rebuild that runs out of time
# leaves the least mixed library.
hard <- tools::package_dependencies(todo, available, recursive = TRUE)
todo <- todo[order(lengths(hard), todo)]
for (some in split(todo, (seq_along(todo) - 1L) %/% 40L)) {
    if (Sys.time() > stop_at) {
        cat("out of time, the rest waits for the next run\n")
        break
    }
    if (!rebuild) some <- union(setdiff(some, have()), intersect(some, rownames(old)))
    if (length(some))
        utils::install.packages(some, lib, available = available, dependencies = NA, type = "source")
}
unlink(Sys.glob(file.path(lib, "00LOCK*")), recursive = TRUE)
missing <- setdiff(want, have())
cat(sprintf("library: %d packages installed, %d of the list missing\n", length(have()), length(missing)))
if (length(missing)) cat(strwrap(paste(sort(missing), collapse = " "), prefix = "  "), sep = "\n")
