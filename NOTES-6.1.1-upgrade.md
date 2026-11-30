# rgcam notebook on the JupyterHub 6.1.1 base image

Date: 2026-11-25. Base: `msdlive-platform` branch `emudhra-ca-update-v2`
(see `jupyter/base-jupyter-notebook/NOTES-6.1.1-upgrade.md` there). Only `Dockerfile` changed; the notebooks,
`entrypoint.sh`, `docker-compose.yml` and `msdlive_hooks` are untouched.

## What changed in `Dockerfile`

- **One `mamba install`** replaces `conda install -c conda-forge imagemagick`, the CRAN `magick` build, `conda install udunits libgdal gdal geos proj`
  and `conda install r-terra r-sf`. It installs `imagemagick udunits libgdal gdal geos proj r-magick r-terra r-sf` from conda-forge.
  `conda install` fails on the new base (`PackagesNotFoundInChannelsError: blas*.*`), and compiling `magick` from CRAN cannot find conda's Magick++ headers.
  `mamba` is a drop-in replacement for `conda` (same packages and channel).
- **`ENV PROJ_DATA` and `GDAL_DATA`.** conda only sets them when an environment is activated, which the notebook server and R kernel do not do.
  Without them `sf` cannot find `proj.db` and every CRS is empty, so `rmap.ipynb` fails in `st_transform`.
- **Two build-time checks.** `install.packages()` only warns when a package fails, so the build would stay green with a broken image. One `RUN` loads every R package the
  notebooks use, the other creates a CRS and transforms a box (catches the `PROJ_DATA` problem).

Resulting versions: R 4.5.3, GDAL 3.13.3, PROJ 9.9.0, GEOS 3.14.1, Java 11.0.33 (BaseX 9.5.2), rgcam 1.2.0.

## How it was tested (2026-11-25)

- Built without editing `FROM` (it is still `...datascience-notebook:latest`, which on GHCR is still the old image):
  `docker build --build-context ghcr.io/msd-live/jupyter/datascience-notebook:latest=docker-image://msdlive-notebook:test -t rgcam-newbase:test .`
  where `msdlive-notebook:test` is the local base image build from `msdlive-platform/jupyter/base-jupyter-notebook`.
- Ran all cells of `rgcam`, `rchart` and `rmap` against the real training database: no errors. 1, 16 and 10 plots/maps; roughly 30 s, 70 s and 65 s.
  Plots and maps were also looked at by hand.
- eMudhra: Java (the JDK BaseX uses), curl, Python, Node, pip, git, R and Julia all reject the four bad test chains; versions are at or above the advisory minimums.

Running locally: mount the data **writable** at `/data` (`-v "$PWD/data:/data"`). A read-only mount (`:ro`) fails with
`tbl.basex (Read-only file system)` because BaseX opens its files read-write. Read-only file *permissions* work, because BaseX runs as root;
that is presumably how production is set up.

## Open issues (minor)

1. **`/data` is hard-coded instead of `DATA_DIR`.** Base images set `DATA_DIR` (value `/data`) and the MSD-LIVE templates tell notebook authors to use it
   rather than assume `/data`. Here `/data` is assumed in three places: `queryFile = "/data/queries.xml"` in all three notebooks,
   `-Dorg.basex.DBPATH=/data` in `entrypoint.sh`, and the `msdlive_hooks` plugin (which still looks at `/data/basexdb`; its startup error
   "Source directory '/data/basexdb' does not exist" is harmless and predates this change). The `remoteDBConn('gcamv71_training_basexdb', ...)` cell itself needs no change:
   the database name is resolved by the BaseX server relative to its `DBPATH`. A fix would be `file.path(Sys.getenv("DATA_DIR", "/data"), "queries.xml")` in the notebooks
   and `${DATA_DIR:-/data}` in `entrypoint.sh`. Not related to the eMudhra work, so **not changed**; locally you can keep mounting the data at `/data`.
2. **hdf5 goes from 2.2.0 (base image) to 1.14.6**, because the conda-forge GDAL and netCDF builds require exactly 1.14.6. `h5py` and `pytables` are rebuilt to match
   (same versions). None of the notebooks use HDF5 and `h5py`/`pytables` were not exercised.
3. **`PROJ_DATA`/`GDAL_DATA`** may be needed by any other downstream image that installs `sf`/`terra`. It could be set once in the base image instead.
4. **Not tested:** startup the way the platform does it (per-user home copy, the `activate` hook, 6-7 GB BaseX heap on a small instance), and anything on AWS.
5. Docker Engine on the dev laptop is 29.3.0; the advisory asks for 29.9.2 or newer (host software, not part of the image).

## TODO after the new base image is pushed

- [ ] `docker-compose.yml` has no base-image setting: it builds `Dockerfile`, whose `FROM` is `...datascience-notebook:latest`. Until the new base is on GHCR as `latest`
      it builds on the **old** base. Test with the `--build-context` command above, or wait for the push.
- [ ] The base-image workflow tags pushes from its `dev` branch as `:dev` and from `main` as `:latest`, while this `Dockerfile` always uses `:latest`.
      After a push from `dev`, decide whether to point `FROM` at `:dev` on this repo's `dev` branch (and back to `:latest` for `main`).
      Verified: the shared workflow (`msd-live/build-jupyter-notebook`, `notebook-image-build.yml`) runs `docker build --pull -t <image> .` with no
      `--build-arg`/`--build-context`, so `FROM` is always used as written (`:latest`). Its tag is `dev` for pushes to `dev` or the `trigger-build-dev`
      dispatch, and `latest` for `main` or `trigger-build-latest`. Image name: `ghcr.io/msd-live/jupyter/rgcam-notebook:<tag>`.
- [ ] Rebuild with `docker compose build --pull` so a cached old base is not reused, then run all three notebooks again.
- [ ] Keep `./data:/data` writable in `docker-compose.yml` (no `:ro`).
- [ ] Decide on open issue 1 (`DATA_DIR`) and 3 (`PROJ_DATA` in the base image).
