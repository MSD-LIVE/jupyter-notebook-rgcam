# rgcam notebook on the JupyterHub 6.1.1 base image

- `Dockerfile` changed for the new base
- `entrypoint.sh`, `msdlive_hooks/activate.py` and `docker-compose.yml` also changed to use `DATA_DIR`

## What changed in `Dockerfile`

- **`ARG BASE_TAG=latest` before `FROM`** (`FROM ...datascience-notebook:${BASE_TAG}`). The shared build workflow (`msd-live/build-jupyter-notebook`)
  passes `--build-arg BASE_TAG=dev` for `dev` builds and `latest` for `main`
- **One `mamba install`** replaces `conda install -c conda-forge imagemagick`, the CRAN `magick` build, `conda install udunits libgdal gdal geos proj`
  and `conda install r-terra r-sf`. It installs `imagemagick udunits libgdal gdal geos proj r-magick r-terra r-sf` from conda-forge.
  `conda install` fails on the new base (`PackagesNotFoundInChannelsError: blas*.*`), and compiling `magick` from CRAN cannot find conda's Magick++ headers.
  `mamba` is a drop-in replacement for `conda` (same packages and channel).
- **`ENV PROJ_DATA` and `GDAL_DATA`.** conda only sets them when an environment is activated, which the notebook server and R kernel do not do.
  Without them `sf` cannot find `proj.db` and every CRS is empty, so `rmap.ipynb` fails in `st_transform`.
- **Two build-time checks.** `install.packages()` only warns when a package fails, so the build would stay green with a broken image. One `RUN` loads every R package the
  notebooks use, the other creates a CRS and transforms a box (catches the `PROJ_DATA` problem).

Resulting versions: R 4.5.3, GDAL 3.13.3, PROJ 9.9.0, GEOS 3.14.1, Java 11.0.33 (BaseX 9.5.2), rgcam 1.2.0.


## DATA_DIR changes

1. **`DATA_DIR` instead of a hard-coded `/data` (fixed 2026-11-30).** Base images set `DATA_DIR` (value `/data`) and the MSD-LIVE templates tell notebook authors to use it
   rather than assume `/data`. All three places now read it and fall back to `/data` if it is unset:
   - in the three notebooks (source lines only; saved output text is untouched)
   - in `entrypoint.sh`
   - in `msdlive_hooks/activate.py`

## Open items - minor

1. **hdf5 goes from 2.2.0 (base image) to 1.14.6**, because the conda-forge GDAL and netCDF builds require exactly 1.14.6. `h5py` and `pytables` are rebuilt to match
   (same versions). None of the notebooks use HDF5 and `h5py`/`pytables` were not exercised.
