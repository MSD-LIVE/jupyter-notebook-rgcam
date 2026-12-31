ARG BASE_TAG=latest
FROM ghcr.io/msd-live/jupyter/datascience-notebook:${BASE_TAG}

# Install Java
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y wget openjdk-11-jre-headless unzip

# Install the full BaseX package
RUN cd / && \
    wget https://files.basex.org/releases/9.5.2/BaseX952.zip && \
    unzip BaseX952.zip && \
    rm BaseX952.zip

# We will need the "ModelInterface" from rgcam to be able to organize query results into tables
RUN cd / && \
    wget https://github.com/JGCRI/rgcam/archive/refs/tags/v1.2.0.zip && \
    unzip v1.2.0.zip && \
    mv rgcam-1.2.0/inst/ModelInterface/ModelInterface.jar /basex/lib/ && \
    rm -r v1.2.0.zip rgcam-1.2.0

RUN chmod -R 777 /basex

# Add our custom .basex config file
COPY .basex /basex/.basex

RUN R -e "install.packages('remotes', repos='https://cloud.r-project.org')"
# Pin to v1.2.0 (latest tag, consistent with ModelInterface jar above) and skip
# vignette build: rgcam-usecases.Rmd uses group_by_() which is defunct in dplyr 1.0+
RUN R -e "remotes::install_github('JGCRI/rgcam', ref='v1.2.0', build_vignettes=FALSE)"
RUN R -e "install.packages('devtools', repos='https://cloud.r-project.org')"

# ImageMagick, the geospatial libraries and the R packages that link against them, all from
# conda-forge so they are built against each other (compiling 'magick' from CRAN fails: it
# cannot find conda's Magick++ headers).
# mamba, not conda: with conda 26.9 in the base image this install fails with
# "PackagesNotFoundInChannelsError: blas*.*", and the old r-terra/r-sf solve took hours.
# It rebuilds hdf5/h5py/pytables against hdf5 1.14 (hdf5 2.2.0 -> 1.14.6) and nothing else changes version.
RUN mamba install -y imagemagick udunits libgdal gdal geos proj r-magick r-terra r-sf && \
    mamba clean --all -f -y && \
    fix-permissions "${CONDA_DIR}"
# PROJ and GDAL find their data files (proj.db, ...) through these variables, which conda only
# sets when an environment is *activated* (etc/conda/activate.d/proj4-activate.sh). The notebook
# server and its R kernel are started without activating conda, so without these 'sf' reports
# "proj_create_from_database: Open of /opt/conda/share/proj failed" and every CRS is empty
# (rmap.ipynb then fails in sf::st_transform).
ENV PROJ_DATA=${CONDA_DIR}/share/proj \
    GDAL_DATA=${CONDA_DIR}/share/gdal
RUN apt-get update && apt-get install -y g++
RUN R -e "remotes::install_github('JGCRI/jgcricolors', dependencies=TRUE)"
RUN R -e "remotes::install_github('JGCRI/rchart', dependencies=TRUE)"
RUN R -e "options(timeout=300); remotes::install_github('JGCRI/rmap', dependencies=TRUE)"

# install.packages() only warns when a package fails to build, so the build would stay green with a
# broken image. Fail the build if a package the notebooks use cannot be loaded.
RUN Rscript -e 'pkgs <- c("rgcam", "rchart", "rmap", "jgcricolors", "devtools", "magick", "terra", "sf", "dplyr", "tidyr", "ggplot2", "magrittr"); bad <- pkgs[!vapply(pkgs, function(p) requireNamespace(p, quietly = TRUE), logical(1))]; if (length(bad)) { cat("R packages that fail to load:", bad, "\n"); quit(status = 1) }'
# ...and that the geospatial stack really works: loading 'sf' succeeds even when PROJ cannot find
# its database, the failure only shows when a CRS is used (see PROJ_DATA above).
RUN Rscript -e 'suppressMessages(library(sf)); x <- st_crs(4326); if (is.na(x$input)) { cat("PROJ database not found: sf cannot create a CRS\n"); quit(status = 1) }; b <- st_as_sfc(st_bbox(c(xmin=-10, ymin=-10, xmax=10, ymax=10), crs = x)); st_transform(b, 3857); invisible(magick::image_blank(10, 10))'

# copy the notebooks to the container
COPY notebooks /home/jovyan/notebooks

# install the msdlive plugin in order for the msdlive labs extension to discover it via entry points and
# copy the files to /basex/data dir
COPY msdlive_hooks /srv/jupyter/extensions/msdlive_hooks
RUN pip install /srv/jupyter/extensions/msdlive_hooks

# Copy the entrypoint script
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

# Set the entrypoint
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
