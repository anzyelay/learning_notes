#!/usr/bin/env python3

import csv
from datetime import datetime
from pathlib import Path
import argparse

import matplotlib.pyplot as plt

CSV_FILE_DIR = "/tmp/1126"

def plot_rss_png(csv_file, output_file):

    timestamps = []

    rss = []
    rssanon = []
    anonymous = []

    slab = []
    sunreclaim = []

    memavail = []
    cached = []

    leak_x = []
    leak_y = []

    high_x = []
    high_y = []

    warn_x = []
    warn_y = []

    critical_x = []
    critical_y = []

    with open(csv_file, newline="") as f:

        reader = csv.DictReader(f)
        last_rss = 0
        last_anon = 0
        last_anonymous = 0

        for row in reader:

            try:
                ts = datetime.strptime(
                    row["timestamp"],
                    "%Y-%m-%d %H:%M:%S"
                )

                rss_val = int(row["rss_kb"])
                anon_val = int(row["rssanon_kb"])
                anonymous_val = int(row["anonymous_kb"])
                rss_d = abs(rss_val - last_rss)
                anon_d = abs(anon_val - last_anon)
                anonymous_d = abs(anonymous_val - last_anonymous)
                if ( anonymous_d > 10 * (rss_d + anon_d + 1) ):
                    anonymous_val = last_anonymous

                slab_val = int(row["slab_kb"])
                sun_val = int(row["sunreclaim_kb"])

                avail_val = int(row["memavail_kb"])
                if row["cached_kb"]:
                    cached_val = int(row["cached_kb"])
                else:
                    cached_val = 0

            except Exception:
                continue

            timestamps.append(ts)

            rss.append(rss_val / 1024)
            rssanon.append(anon_val / 1024)
            anonymous.append(anonymous_val / 1024)

            last_rss = rss_val
            last_anon = anon_val
            last_anonymous = anonymous_val

            slab.append(slab_val / 1024)
            sunreclaim.append(sun_val / 1024)

            memavail.append(avail_val / 1024)
            cached.append(cached_val / 1024)

            leak_alarm = row["leak_alarm"]
            usage_alarm = row["usage_alarm"]

            if leak_alarm == "LEAK":
                leak_x.append(ts)
                leak_y.append(rss_val / 1024)

            if usage_alarm == "HIGH":
                high_x.append(ts)
                high_y.append(rss_val / 1024)

            elif usage_alarm == "WARNING":
                warn_x.append(ts)
                warn_y.append(rss_val / 1024)

            elif usage_alarm == "CRITICAL":
                critical_x.append(ts)
                critical_y.append(rss_val / 1024)

    ##########################################################################

    fig, (ax1, ax2, ax3) = plt.subplots(
        3,
        1,
        figsize=(16, 12),
        sharex=True
    )

    ##########################################################################
    # User Space
    ##########################################################################

    ax1.plot(timestamps, rss, label="RSS")
    ax1.plot(timestamps, rssanon, label="RssAnon", linewidth=2)
    ax1.plot(timestamps, anonymous, label="Anonymous")

    if leak_x:
        ax1.scatter(
            leak_x,
            leak_y,
            c='red',
            marker='x',
            s=80,
            label='LEAK'
        )

    if high_x:
        ax1.scatter(
            high_x,
            high_y,
            c='orange',
            s=20,
            label='HIGH'
        )

    if warn_x:
        ax1.scatter(
            warn_x,
            warn_y,
            c='red',
            s=20,
            label='WARNING'
        )

    if critical_x:
        ax1.scatter(
            critical_x,
            critical_y,
            c='darkred',
            marker='*',
            s=120,
            label='CRITICAL'
        )

    ax1.axvline(
        timestamps[0],
        color="orange",
        linestyle="--",
        label="start here"
    )

    ax1.set_ylabel("MB")
    ax1.set_title("User Space Memory")
    ax1.grid(True)
    ax1.legend()

    ##########################################################################
    # Kernel Memory
    ##########################################################################

    ax2.plot(
        timestamps,
        slab,
        label="Slab",
        linewidth=2
    )

    ax2.plot(
        timestamps,
        sunreclaim,
        label="SUnreclaim",
        linewidth=2
    )

    ax2.set_ylabel("MB")
    ax2.set_title("Kernel Memory")
    ax2.grid(True)
    ax2.legend()

    ##########################################################################
    # System Available Memory
    ##########################################################################

    ax3.plot(
        timestamps,
        memavail,
        color="green",
        label="MemAvailable",
        linewidth=2
    )

    ax3.plot(
        timestamps,
        cached,
        color="blue",
        label="Cached"
    )

    ax3.axhline(
        25,
        color="orange",
        linestyle="--",
        label="25MB Warning"
    )

    ax3.axhline(
        10,
        color="red",
        linestyle="--",
        label="10MB Critical"
    )

    ax3.set_ylabel("MB")
    ax3.set_title("System Available Memory")
    ax3.grid(True)
    ax3.legend()

    ##########################################################################

    plt.xticks(rotation=30)

    plt.tight_layout()

    plt.savefig(
        output_file,
        dpi=150
    )

    print("saved:", output_file)


if __name__ == "__main__":

    parse = argparse.ArgumentParser(
        description="Plot RSS from CSV files"
    )
    parse.add_argument("csv_file_dir", type=str, help="Directory containing CSV files")
    args = parse.parse_args()

    for csv_file in Path(args.csv_file_dir).glob("rss_*.csv"):
        output_file = str(csv_file).replace(".csv", ".png")
        plot_rss_png(csv_file, output_file)
