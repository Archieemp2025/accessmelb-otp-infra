#!/bin/bash

set -euo pipefail

OTP_DIR="$HOME/otp"
DATA_DIR="$OTP_DIR/otp-data"
BACKUP_DIR="$OTP_DIR/backup"
LOG_FILE="$OTP_DIR/logs/rebuild-$(date +%Y%m%d-%H%M%S).log"

echo "[$(date)] Starting rebuild" | tee -a "$LOG_FILE"

STAGING="$DATA_DIR/staging"
rm -rf "$STAGING"
mkdir -p "$STAGING"
cd "$STAGING"

echo "[$(date)] Downloading GTFS" | tee -a "$LOG_FILE"
curl -L -f -o gtfs.zip https://data.ptv.vic.gov.au/downloads/gtfs.zip 2>&1 | tee -a "$LOG_FILE"

echo "[$(date)] Preparing GTFS zips" | tee -a "$LOG_FILE"
mkdir -p work
unzip -q -o gtfs.zip -d work

for mode_num in 2 3 4; do
  case $mode_num in
    2) mode_name="metro" ;;
    3) mode_name="tram" ;;
    4) mode_name="bus" ;;
  esac

  cd work/$mode_num
  unzip -q -o google_transit.zip -d ${mode_name}_temp
  cd ${mode_name}_temp
  zip -q -r "$STAGING/${mode_name}_gtfs.zip" .
  cd "$STAGING"
done

rm -rf work gtfs.zip

echo "[$(date)] Downloading OSM" | tee -a "$LOG_FILE"
curl -L -f -o victoria.osm.pbf \
  https://download.geofabrik.de/australia-oceania/australia/victoria-latest.osm.pbf \
  2>&1 | tee -a "$LOG_FILE"

echo "[$(date)] Clipping OSM" | tee -a "$LOG_FILE"
osmium extract \
  --bbox 144.55,-38.50,145.55,-37.40 \
  --output greater-melbourne.osm.pbf \
  --strategy complete_ways \
  --overwrite \
  victoria.osm.pbf

rm victoria.osm.pbf

echo "[$(date)] Moving files into place" | tee -a "$LOG_FILE"
mv -f metro_gtfs.zip tram_gtfs.zip bus_gtfs.zip greater-melbourne.osm.pbf "$DATA_DIR/"

if [ -f "$DATA_DIR/graph.obj" ]; then
  cp "$DATA_DIR/graph.obj" "$BACKUP_DIR/graph.obj.previous"
  echo "[$(date)] Existing graph backed up" | tee -a "$LOG_FILE"
fi

echo "[$(date)] Building new graph" | tee -a "$LOG_FILE"
docker run --rm \
  -e JAVA_TOOL_OPTIONS='-Xmx6g' \
  -e TZ='Australia/Melbourne' \
  -v "$DATA_DIR:/var/opentripplanner" \
  docker.io/opentripplanner/opentripplanner:latest --build --save \
  2>&1 | tee -a "$LOG_FILE"

echo "[$(date)] Restarting OTP" | tee -a "$LOG_FILE"
docker restart otp

cd "$OTP_DIR"
rm -rf "$STAGING"

echo "[$(date)] Rebuild complete" | tee -a "$LOG_FILE"
