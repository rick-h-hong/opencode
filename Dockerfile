# ---------------------------------------------------------------------------
# Version pins — bump everything here when upgrading.
#
# MAGIC_CONTEXT_VERSION pins both the CLI and the vendored opencode plugin on
# purpose: they release in lockstep and must stay in lockstep. Each ARG is also
# a build-arg, so any of them can be overridden per-build.
# ---------------------------------------------------------------------------
ARG OPENCODE_VERSION=2.6.7
ARG MAGIC_CONTEXT_VERSION=0.49.181
ARG MERMAID_CLI_VERSION=12.2.0
ARG GRADLE_VERSION=9.8.1
ARG ANDROID_SDK_VERSION=34
ARG ANDROID_BUILD_TOOLS_VERSION=34.0.0

FROM ghcr.io/anomalyco/opencode:${OPENCODE_VERSION}

# Re-declare the version ARGs so the instructions below can use them; they
# inherit the values (defaults or --build-arg overrides) from the block above.
# ARGs declared before FROM are otherwise FROM-only.
ARG MAGIC_CONTEXT_VERSION
ARG MERMAID_CLI_VERSION
ARG GRADLE_VERSION
ARG ANDROID_SDK_VERSION
ARG ANDROID_BUILD_TOOLS_VERSION

# The container runs as the invoking host user (see oc: --user UID:GID).
# The user building the image is the one running it, so hand /workspace and
# /home/user over to their uid:gid:
#   docker build --build-arg USER_ID=$(id -u) --build-arg GROUP_ID=$(id -g) ...
ARG USER_ID=1000
ARG GROUP_ID=1000

ENV ANDROID_HOME=/opt/android-sdk
ENV PATH="$PATH:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/build-tools/${ANDROID_BUILD_TOOLS_VERSION}:/opt/gradle-${GRADLE_VERSION}/bin"

# Offline-friendly: skip opencode's startup update check (opencode.ai) and the
# models.dev fetch, which each stall ~10s per start when there is no internet.
# The magic-context plugin's own update checker is disabled via auto_update:
# false in its user-level config (~/.config/cortexkit/magic-context.jsonc).
ENV OPENCODE_DISABLE_AUTOUPDATE=1
ENV OPENCODE_DISABLE_MODELS_FETCH=1

RUN apk add --no-cache git nodejs npm go bash python3 openssh-client openjdk17 unzip curl make gcompat libgcc chromium poppler-utils \
  && npm install -g @cortexkit/magic-context@${MAGIC_CONTEXT_VERSION} @mermaid-js/mermaid-cli@${MERMAID_CLI_VERSION}

# Vendor the opencode plugin into the image: opencode loads it from a local
# path (see "plugins" in opencode.json) instead of npm-installing it into a
# fresh ~/.cache/opencode/npm/<pkg>@<ver>/<epoch-ms>/ dir on every start,
# which requires network access and stalls/fails when offline.
RUN npm install --prefix /opt/opencode-plugins @cortexkit/opencode-magic-context@${MAGIC_CONTEXT_VERSION}

RUN mkdir -p /workspace \
    /home/user/.config/opencode \
    /home/user/.local/share/opencode \
    /home/user/.local/state/opencode \
    /home/user/.local/share/cortexkit \
    /home/user/.android \
    /home/user/.cache/opencode \
    /home/user/.opencode \
    /home/user/.ssh

# Android SDK: cmdline-tools, then the platform/build-tools packages (versions
# from the ARG block above), into /opt/android-sdk
RUN java -version \
  && mkdir -p "$ANDROID_HOME/cmdline-tools" \
  && curl -fsSL -o /tmp/cmdline-tools.zip \
      "https://dl.google.com/android/repository/commandlinetools-linux-12266719_latest.zip" \
  && unzip -q /tmp/cmdline-tools.zip -d "$ANDROID_HOME/cmdline-tools" \
  && mv "$ANDROID_HOME/cmdline-tools/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest" \
  && rm /tmp/cmdline-tools.zip \
  && yes | "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --sdk_root="$ANDROID_HOME" --licenses \
  && "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --sdk_root="$ANDROID_HOME" \
      "platforms;android-${ANDROID_SDK_VERSION}" "build-tools;${ANDROID_BUILD_TOOLS_VERSION}" "platform-tools"

# Gradle (Alpine ships no gradle package), runs on the image's openjdk17.
# The sha256 below is for gradle-${GRADLE_VERSION}-bin.zip — update it when
# bumping GRADLE_VERSION.
RUN curl -fsSL -o /tmp/gradle-${GRADLE_VERSION}-bin.zip \
       "https://services.gradle.org/distributions/gradle-${GRADLE_VERSION}-bin.zip" \
  && echo "dce76f55f8e251a3a1f130eb120f30b3d271de2b76c9b0729d316b5a1b6dc01f  /tmp/gradle-${GRADLE_VERSION}-bin.zip" | sha256sum -c - \
  && unzip -q /tmp/gradle-${GRADLE_VERSION}-bin.zip -d /opt \
  && rm /tmp/gradle-${GRADLE_VERSION}-bin.zip \
  && gradle --version

COPY opencode.json /home/user/.config/opencode/opencode.json
COPY cli.json /home/user/.config/opencode/cli.json
# magic-context historian config: baked in user-level so it applies in every
# project even when /workspace is not mounted (project-level .cortexkit/
# magic-context.jsonc, if present, merges on top).
COPY .cortexkit/magic-context.jsonc /home/user/.config/cortexkit/magic-context.jsonc

# Bake STRATA_API_KEY (read from .env by the Makefile) into the copied config:
# the repo keeps the {env:STRATA_API_KEY} placeholder so git stays clean, and
# with an empty build-arg the placeholder remains — oc then supplies the key at
# runtime (.env / OC_ENV_FILE / ~/.config/oc/.env). A baked key is readable by
# anyone with the image: do not share or push it. Re-run make build to rotate.
ARG STRATA_API_KEY=""
RUN if [ -n "$STRATA_API_KEY" ]; then \
      sed -i "s|{env:STRATA_API_KEY}|${STRATA_API_KEY}|" \
        /home/user/.config/opencode/opencode.json; \
    fi

RUN chown -R "${USER_ID}:${GROUP_ID}" /workspace /home/user "$ANDROID_HOME" \
  && chmod 755 /home/user \
  && chmod 700 /home/user/.ssh

WORKDIR /workspace
