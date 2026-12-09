#!/bin/sh
# Runs inside an InvenTree container: loads InvenTree's official demo dataset (pinned) into an
# empty database, then applies our demo setup (seed.py). Called by run.sh.
set -eu

# https://github.com/inventree/demo-dataset, branch 1.7.x (matches the InvenTree image).
DATASET_COMMIT=0959c32c220d2d1a31634625859e276c72cf7278
DATASET=/tmp/demo-dataset

git init -q "$DATASET"
git -C "$DATASET" fetch -q --depth 1 https://github.com/inventree/demo-dataset "$DATASET_COMMIT"
git -C "$DATASET" checkout -q FETCH_HEAD

invoke update --skip-backup
# Media first: the import builds thumbnails from these files.
mkdir -p "$INVENTREE_MEDIA_ROOT"
cp -r "$DATASET/media/." "$INVENTREE_MEDIA_ROOT/"
invoke import-records --clear --ignore-nonexistent --filename "$DATASET/inventree_data.json"
cd "$INVENTREE_BACKEND_DIR/InvenTree"
python manage.py shell -c "exec(open('/demo/seed.py').read())"
