#!/usr/bin/env bash
# LionTech Academy · Kubernetes Lesson 1
# Delete everything startup.sh created in AWS (servers, disks, network, SSH key) and the local files.
#
#   ./destroy.sh        # asks for confirmation
#   ./destroy.sh -y     # no question (for scripts)
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
assume_yes=false
[ "${1:-}" = "-y" ] && assume_yes=true

cd "$here/terraform"
if [ ! -f terraform.tfstate ] || ! terraform state list 2>/dev/null | grep -q .; then
  echo "Nothing to destroy: Terraform has no resources in this folder."
  exit 0
fi

echo "This deletes your Lesson 1 cluster and everything Terraform created for it:"
terraform state list | sed 's/^/  - /'
if ! $assume_yes; then
  read -r -p "Type 'destroy' to continue: " answer
  [ "$answer" = "destroy" ] || { echo "Cancelled. Nothing was deleted."; exit 1; }
fi

terraform destroy -input=false -auto-approve

rm -f "$here/kubeconfig" "$here/ansible/inventory.ini" "$here"/ansible/*.pem
printf '\n\033[1;32mAll lab resources are deleted. AWS has stopped charging for this cluster.\033[0m\n'
echo "Tip: check the EC2 console (Instances) in your region if you want to see it for yourself."
