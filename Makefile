# Rebuild the opencode container image.
#   make build     build the image (as the user that will run it)
#   make run       quick smoke test: node/go/gradle/java versions inside
#
# Override the image name (default oc-local, matching oc's default):
#   make build IMAGE=my-image

IMAGE ?= oc-local

# STRATA_API_KEY from .env (if present) — baked into the image's opencode.json
# at build time (the repo keeps the {env:STRATA_API_KEY} placeholder).
STRATA_API_KEY := $(shell [ -f .env ] && sed -n 's/^STRATA_API_KEY=//p' .env | head -n 1)

.PHONY: build run clean

build:
	docker build --build-arg USER_ID=$(shell id -u) --build-arg GROUP_ID=$(shell id -g) --build-arg "STRATA_API_KEY=$(STRATA_API_KEY)" -t $(IMAGE) .

run:
	docker run --rm --entrypoint sh $(IMAGE) -c \
		'node -v && go version && java -version 2>&1 && gradle -v 2>&1 | grep Gradle'

clean:
	docker image rm $(IMAGE) 2>/dev/null || true
