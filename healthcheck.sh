#!/bin/sh
# Healthy when postfix master runs and something listens on port 25 (no connection, so no log noise).
postfix status >/dev/null 2>&1 || exit 1
netstat -ln 2>/dev/null | grep -Eq '[:.]25[[:space:]]' || exit 1
