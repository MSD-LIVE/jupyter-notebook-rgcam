# rgcam notebook on the JupyterHub 6.1.1 base image

Date: 2026-11-25. Base: `msdlive-platform` branch `emudhra-ca-update-v2`
(see `jupyter/base-jupyter-notebook/NOTES-6.1.1-upgrade.md` there). `Dockerfile` changed for the new base; on 2026-11-30 the three notebooks,
`entrypoint.sh`, `msdlive_hooks/activate.py` and `docker-compose.yml` also changed to use `DATA_DIR` (open issue 1).

## What changed in `Dockerfile`

- **`ARG BASE_TAG=latest` before `FROM`** (`FROM ...datascience-notebook:${BASE_TAG}`). The shared build workflow (`msd-live/build-jupyter-notebook`)
  passes `--build-arg BASE_TAG=dev` for `dev` builds and `latest` for `main`, so `dev` images build on the base's `:dev` tag. Local builds default to `latest`.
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

- Built with the default `BASE_TAG=latest` (on GHCR that is still the old image), overriding the base via build context:
  `docker build --build-context ghcr.io/msd-live/jupyter/datascience-notebook:latest=docker-image://msdlive-notebook:test -t rgcam-newbase:test .`
  where `msdlive-notebook:test` is the local base image build from `msdlive-platform/jupyter/base-jupyter-notebook`.
- Ran all cells of `rgcam`, `rchart` and `rmap` against the real training database: no errors. 1, 16 and 10 plots/maps; roughly 30 s, 70 s and 65 s.
  Plots and maps were also looked at by hand.
- eMudhra: Java (the JDK BaseX uses), curl, Python, Node, pip, git, R and Julia all reject the four bad test chains; versions are at or above the advisory minimums.

Running locally: mount the data at `/home/jovyan/data` and set `DATA_DIR` to it (as `docker-compose.yml` does; or `-e DATA_DIR=/data -v "$PWD/data:/data"`).
A Docker `:ro` mount fails with `tbl.basex (Read-only file system)` because BaseX opens its database files read-write; read-only file *permissions* work (BaseX runs as root).
On AWS `/data` is read-only by MSD-LIVE policy; see open issue 6.

## Open issues (minor)

1. **`DATA_DIR` instead of a hard-coded `/data` (fixed 2026-11-30).** Base images set `DATA_DIR` (value `/data`) and the MSD-LIVE templates tell notebook authors to use it
   rather than assume `/data`. All three places now read it and fall back to `/data` if it is unset:
   - in the three notebooks (source lines only; saved output text is untouched)
   - in `entrypoint.sh`
   - in `msdlive_hooks/activate.py`
2. **hdf5 goes from 2.2.0 (base image) to 1.14.6**, because the conda-forge GDAL and netCDF builds require exactly 1.14.6. `h5py` and `pytables` are rebuilt to match
   (same versions). None of the notebooks use HDF5 and `h5py`/`pytables` were not exercised.

3. **`PROJ_DATA`/`GDAL_DATA`** may be needed by any other downstream image that installs `sf`/`terra`. It could be set once in the base image instead.

4. **BaseX and the read-only `/data` on AWS.** MSD-LIVE policy: `/data` is mounted read-only from S3 and notebooks must not assume write access to it.
   BaseX writes to its database directory, and `entrypoint.sh` points `DBPATH` at `/data` (commit `19fe9de`, 2025-05-05, "Changed data server path").
   The earlier design (Feb 2025) had `DBPATH=/basex/data` (still set in `.basex`) and the `activate` hook copied `/data/basexdb` into `/basex/data`; the hook still does that
   copy, but only if `/data/basexdb` exists, and the local test data has the databases directly under the data folder, not in `basexdb`.
   Locally, a Docker `:ro` mount breaks BaseX but read-only permissions do not.
   **Checked 2026-11-30 on the currently deployed (old-base) image:** `rchart` ran and produced charts, so BaseX works with `DBPATH=/data` on the AWS mount.
   Not yet recorded: the mount options (`findmnt -T /data`) and whether the same holds on the new image, which differs only in the base, `DATA_DIR` handling and the R/GDAL stack.

## TODO after the new base image is pushed

- [ ] `docker-compose.yml` has no base-image setting: it builds `Dockerfile`, whose `FROM` is `...datascience-notebook:latest`. Until the new base is on GHCR as `latest`
      it builds on the **old** base. Test with the `--build-context` command above, or wait for the push.
- [ ] Rebuild with `docker compose build --pull` so a cached old base is not reused, then run all three notebooks again.
- [ ] Decide on open issue 2 (hdf5) and 3 (`PROJ_DATA` in the base image).
- [ ] Run the three notebooks on dev with the new image and confirm BaseX starts on the AWS `/data` mount (open issue 6).
