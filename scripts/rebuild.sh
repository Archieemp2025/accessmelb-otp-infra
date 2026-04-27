#!/bin/bash
#
# AccessMelb OTP weekly rebuild (GTFS-only)
# Uses existing OSM, refreshes GTFS, rebuilds graph

set -euo pipefail

OTP_DIR="$HOME/otp"
DATA_DIR="$OTP_DIR/otp-data"
BACKUP_DIR="$OTP_DIR/backup"
LOG_DIR="$OTP_DIR/logs"
LOG_FILE="$LOG_DIR/rebuild-$(date +%Y%m%d-%H%M%S).log"

echo "[$(date)] Starting rebuild" | tee -a "$LOG_FILE"

# --- Step 0: Check required OSM file exists ---
if [ ! -f "$DATA_DIR/greater-melbourne.osm.pbf" ]; then
  echo "ERROR: OSM file not found. Run initial setup first." | tee -a "$LOG_FILE"
  exit 1
fi

# --- Step 1: Create staging folder ---
STAGING="$DATA_DIR/staging"
rm -rf "$STAGING"
mkdir -p "$STAGING"
cd "$STAGING"

# --- Step 2: Download latest GTFS ---
echo "[$(date)] Downloading GTFS" | tee -a "$LOG_FILE"
curl -L -f -o gtfs.zip https://data.ptv.vic.gov.au/downloads/gtfs.zip 2>&1 | tee -a "$LOG_FILE"

# --- Step 3: Extract and repackage GTFS ---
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

# --- Step 4: Move GTFS into data directory ---
echo "[$(date)] Moving GTFS files" | tee -a "$LOG_FILE"
mv -f metro_gtfs.zip tram_gtfs.zip bus_gtfs.zip "$DATA_DIR/"

# --- Step 5: Backup existing graph ---
if [ -f "$DATA_DIR/graph.obj" ]; then
  cp "$DATA_DIR/graph.obj" "$BACKUP_DIR/graph.obj.previous"
  echo "[$(date)] Backed up existing graph" | tee -a "$LOG_FILE"
fi

# --- Step 6: Build new graph ---
echo "[$(date)] Building new graph" | tee -a "$LOG_FILE"

docker run --rm \
  -e JAVA_TOOL_OPTIONS='-Xmx6g' \
  -e TZ='Australia/Melbourne' \
  -v "$DATA_DIR:/var/opentripplanner" \
  docker.io/opentripplanner/opentripplanner:latest \
  --build --save \
  2>&1 | tee -a "$LOG_FILE"

# --- Step 7: Restart OTP container ---
echo "[$(date)] Restarting OTP container" | tee -a "$LOG_FILE"
docker restart otp

# --- Step 8: Cleanup ---
cd "$OTP_DIR"
rm -rf "$STAGING"

echo "[$(date)] Rebuild complete" | tee -a "$LOG_FILE"
