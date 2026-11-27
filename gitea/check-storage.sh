#!/bin/sh
set -eu

awk '
    $5 == "/mnt/storage" && $(NF-2) == "ext4" && $(NF-1) == "/dev/sda2" { found = 1 }
    END {
        if (!found) {
            print "Expected Storage disk /dev/sda2 is not mounted at /mnt/storage" > "/dev/stderr"
            exit 1
        }
    }
' /host-mountinfo
