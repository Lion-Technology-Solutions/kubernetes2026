#!/usr/bin/env bash
# LionTech Academy · Kubernetes · Lesson 3
# Ask the app "which version and which Pod answered?" twice a second, so you can watch a
# rolling update, a recreate or a blue/green switch happen live. Leave it running in its own terminal.
#
#   ./watch-versions.sh                  # the frontend (NodePort Service frontend, port 30080)
#   ./watch-versions.sh -s lthms-web     # the blue/green Service (port 30081)
#   ./watch-versions.sh -a               # every service, through the frontend's /api/system page
#   ./watch-versions.sh -u http://3.x.x.21:30080   # any URL you choose
#
# Output:  12:01:07  200  v1.0.0  frontend-6d9c7b9f6-x2kq4
#          12:01:08  200  v2.0.0  frontend-7f8b5c4d8-9hj2m      ← the new version reached you
#          12:01:09  ---  no answer                              ← downtime (you will see this with Recreate)
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
namespace="lthms"
service="frontend"
url=""
all=0
while getopts "n:s:u:ah" opt; do
  case "$opt" in
    n) namespace="$OPTARG" ;;
    s) service="$OPTARG" ;;
    u) url="$OPTARG" ;;
    a) all=1 ;;
    h) sed -n '2,13p' "$0"; exit 0 ;;
    *) exit 1 ;;
  esac
done

if [ -z "$url" ]; then
  cluster="$here/../01-kubeadm-cluster"
  [ -n "${KUBECONFIG:-}" ] || export KUBECONFIG="$cluster/kubeconfig"
  ip="$(cd "$cluster/terraform" 2>/dev/null && terraform output -raw control_plane_public_ip 2>/dev/null)"
  port="$(kubectl get svc "$service" -n "$namespace" -o jsonpath='{.spec.ports[0].nodePort}' 2>/dev/null)"
  [ -n "$ip" ] || { echo "No cluster found (run ../01-kubeadm-cluster/startup.sh), or pass -u http://<node-ip>:<port>"; exit 1; }
  [ -n "$port" ] || { echo "Service $service in namespace $namespace has no NodePort. Apply the Services first."; exit 1; }
  url="http://$ip:$port"
fi
url="${url%/}"

green=$'\033[1;32m'; blue=$'\033[1;34m'; red=$'\033[1;31m'; off=$'\033[0m'
colour() { case "$1" in 2.*) printf '%s' "$green" ;; 1.*) printf '%s' "$blue" ;; *) printf '%s' "$red" ;; esac; }
field() { sed -n "s/.*\"$1\": *\"\{0,1\}\([^\",}]*\)\"\{0,1\}.*/\1/p"; }

echo "Watching $url   (Ctrl+C to stop)"
while true; do
  t="$(date +%H:%M:%S)"
  if [ "$all" = 1 ]; then
    json="$(curl -s -m 2 "$url/api/system")"
    if [ -z "$json" ]; then printf '%s  %s---  no answer%s\n' "$t" "$red" "$off"; sleep 0.5; continue; fi
    line=""
    for entry in $(printf '%s' "$json" | tr '{' '\n' | grep '"service"' | tr -d ' '); do
      name="$(printf '%s' "$entry" | field service)"; ver="$(printf '%s' "$entry" | field version)"
      line="$line  ${name%-service}:$(colour "$ver")${ver:-down}$off"
    done
    printf '%s%s\n' "$t" "$line"
  else
    reply="$(curl -s -m 2 -w ' HTTP%{http_code}' "$url/info")"
    code="${reply##*HTTP}"
    if [ "$code" != 200 ]; then
      printf '%s  %s---  no answer%s\n' "$t" "$red" "$off"
    else
      ver="$(printf '%s' "$reply" | field version)"; pod="$(printf '%s' "$reply" | field pod)"
      printf '%s  200  %sv%-7s%s %s\n' "$t" "$(colour "$ver")" "$ver" "$off" "$pod"
    fi
  fi
  sleep 0.5
done
