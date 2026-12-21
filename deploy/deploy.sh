#!/usr/bin/env bash
# Deploys https://sdilejprani.cz from the Mac: deploy/deploy.sh
#
# The server has no GitHub key, so the commit is pushed to it straight from here.
# Never touched: simplewishlist/local.py, data/ (SQLite), media/, logs/.
# Not deployed: nginx vhost, /etc/uwsgi-apps/simplewishlist.ini and the systemd units.
set -euo pipefail
cd "$(dirname "$0")/.."

HOST=flaim@oram.cz
DIR=/www/simplewishlist

# Only exactly what is on origin/master can be deployed.
if [ -n "$(git status --porcelain)" ]; then
    echo "Uncommitted changes, not deploying." >&2
    exit 1
fi
git fetch -q origin master
if [ "$(git rev-parse HEAD)" != "$(git rev-parse origin/master)" ]; then
    echo "HEAD differs from origin/master, not deploying. Push or pull first." >&2
    exit 1
fi

git push -q "ssh://$HOST$DIR" HEAD:refs/remotes/origin/master
ssh "$HOST" bash -s -- "$DIR" <<'REMOTE'
set -euo pipefail
umask 022
cd "$1"
py=/home/flaim/.envs/simplewishlist-uv/bin/python
git merge -q --ff-only origin/master
echo "server: $(git log --oneline -1)"
uv pip install -q --python "$py" -r requirements.txt </dev/null
# The database belongs to the site's own user. umask: a log file created here must stay writable for its group (below).
sudo -n -u sdilejprani sh -c 'umask 002 && exec "$1" manage.py migrate --noinput' sh "$py" </dev/null
# static/ belongs to flaim, but loading the settings opens logs/, which only the site's group may write.
sudo -n setpriv --reuid=flaim --regid=sdilejprani --clear-groups "$py" manage.py collectstatic --noinput </dev/null
sudo -n systemctl restart uwsgi-simplewishlist.service
REMOTE

curl -fsS -m 10 --retry 15 --retry-delay 2 --retry-all-errors -o /dev/null https://sdilejprani.cz/ || {
    echo "https://sdilejprani.cz/ does not respond after the deploy. Log: $DIR/logs/uwsgi.log" >&2
    exit 1
}
echo "Deployed $(git rev-parse --short HEAD): https://sdilejprani.cz/"
