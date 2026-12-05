#!/usr/bin/env bash
# CI only (build cache): gives every tracked file an mtime derived from its content (its git blob hash), so
# a restored .build sees unchanged files as unchanged and rebuilds only what differs. A fresh checkout stamps
# every file with the checkout time, which would make a restored cache rebuild everything. Equal stamps for
# different contents need a hash collision in about 50 bits (seconds plus sub-microsecond fraction). Every
# stamp is in the past (2001 to 2009). Refuses to run when the working tree differs from the index.
set -euo pipefail
cd "$(dirname "$0")/.."

if ! git diff --quiet; then
    echo "ci-mtimes: the working tree differs from the index; its stamps would lie" >&2
    exit 1
fi

if perl -MTime::HiRes -e 1 2>/dev/null; then
    git ls-files -s -z | perl -0 -MTime::HiRes=utime -ne '
        chomp;
        my ($meta, $path) = split /\t/, $_, 2;
        my (undef, $sha) = split / /, $meta;
        next if -l $path || !-e $path;
        my $sec = 1000000000 + hex(substr($sha, 0, 7));
        my $ns = hex(substr($sha, 7, 8)) % 1000000000;
        utime(undef, $sec + $ns / 1e9, $path) or die "ci-mtimes: $path: $!\n";
        $n++;
        END { print "ci-mtimes: stamped $n files\n" }'
else
    # No Time::HiRes (the swift Linux image has only perl-base): GNU touch takes @seconds.fraction.
    n=0
    while IFS= read -r -d '' entry; do
        path="${entry#*$'\t'}"
        meta="${entry%%$'\t'*}"
        sha=$(cut -d' ' -f2 <<<"$meta")
        [ -L "$path" ] || [ ! -e "$path" ] && continue
        printf -v ns '%09d' $((16#${sha:7:8} % 1000000000))
        touch -m -d "@$((1000000000 + 16#${sha:0:7})).$ns" -- "$path"
        n=$((n + 1))
    done < <(git ls-files -s -z)
    echo "ci-mtimes: stamped $n files"
fi
