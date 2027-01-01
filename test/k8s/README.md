# Kubernetes PoC lab

This directory contains a disposable local lab for testing the current
controller prototype. It is separate from deploy/, which is the published
installation manifest.

The lab uses Kind with one control-plane and three worker nodes, a one-node
Vault StatefulSet with file storage and Shamir seal, the local Watchdogs
controller image, and the Helm chart from this checkout.

This is not a production deployment. It may use temporary Kubernetes Secrets
for development-only unseal material. The current controller does not yet
implement the native key service, guardian quorum, Watchdogs seal integration,
durable incident state, or the recovery state machine described in docs/.

## Requirements

kind, kubectl, helm, docker

## Start

From the repository root:

    bash test/k8s/scripts/up.sh

The script creates a cluster named watchdogs-lab, builds and loads the
controller image, creates Vault, and installs the chart with AUTO_UNSEAL=false.

Initialize the lab Vault manually:

    bash test/k8s/scripts/init-vault.sh

The generated lab keys are written to the ignored file
test/k8s/.lab/unseal-keys.txt. Never use them for a real cluster.

## Test cases

    bash test/test/run.sh healthy
    bash test/test/run.sh restart
    bash test/test/run.sh seal
    bash test/test/run.sh cleanup-check

See test/test/README.md for the expected result of each case.

## Tear down

    bash test/k8s/scripts/down.sh

This removes only the local Kind cluster and the ignored lab state.
