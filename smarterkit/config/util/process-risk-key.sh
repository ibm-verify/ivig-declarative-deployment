#!/bin/bash
# Copyright IBM Corp. 2026
# SPDX-License-Identifier: MIT

ERRMSG="RISK-KEY: failed to load key (no problem if it has been loaded before)"

if [[ "$HOSTNAME" == *-0 ]]; then
  K="$(sed -n 's/^\s*riskKey:\s*//p' /tmp/isvgimcfg/config.yaml)"
  if [[ -n "$K" && "$K" != "null" ]]; then
    timeout -v 7 /work/loadEnterpriseKey.sh "$K" skip-invalid || echo $ERRMSG
  fi
fi
