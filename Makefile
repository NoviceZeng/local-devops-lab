SHELL := /bin/bash
export PATH := $(HOME)/.docker/bin:$(PATH)

.PHONY: up k8s-up cloud-up test verify capture
up: k8s-up cloud-up

k8s-up:
	./scripts/k8s-up.sh

cloud-up:
	./scripts/cloud-up.sh

test:
	python3 -m unittest discover -s tests -v
	terraform -chdir=cloud/terraform fmt -check -recursive

verify:
	./scripts/verify.sh

capture:
	./scripts/capture.sh
