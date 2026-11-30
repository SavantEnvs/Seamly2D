# syntax=docker/dockerfile:1.7
#
# Seamly2D commit image: builds on the org C/C++ base. Seamly2D is a Qt 6 / qmake project
# that validates its XML files with xerces-c; both come from Debian trixie's apt (Qt 6.8,
# which has the QDomDocument::ParseResult API the code needs).
FROM ghcr.io/savantenvs/base:20261023

ARG COMMIT
ARG REPO_URL
ARG SOURCE_DATE_EPOCH
ARG SANITIZER_FLAGS
ARG COVERAGE_FLAGS=
ARG MAYHEM_JOBS=

USER root
RUN [ -n "$SOURCE_DATE_EPOCH" ] && repro-sources-list.sh || true ; \
    apt-get update && apt-get install -yq --no-install-recommends \
        qt6-base-dev qt6-base-dev-tools qmake6 libxerces-c-dev libgl-dev pkg-config qt6-qpa-plugins \
 && rm -rf /var/lib/apt/lists/*
USER mayhem

USER mayhem
WORKDIR /mayhem
COPY --chown=2000:2000 . /mayhem

# The converter harnesses build a (headless) QApplication; nothing has a display.
ENV QT_QPA_PLATFORM=offscreen

RUN if [ -x /opt/mayhem/ccache/prefill ]; then /opt/mayhem/ccache/prefill bash mayhem/build.sh; \
    else bash mayhem/build.sh; fi

RUN if [ -f mayhem/test.sh ]; then bash mayhem/test.sh; else echo "no mayhem/test.sh — repo ships no functional tests"; fi

LABEL org.opencontainers.image.source="${REPO_URL}" \
      org.opencontainers.image.revision="${COMMIT}" \
      rlenv.tier="commit" \
      rlenv.source_date_epoch="${SOURCE_DATE_EPOCH}" \
      rlenv.user="mayhem"

USER mayhem
WORKDIR /mayhem
