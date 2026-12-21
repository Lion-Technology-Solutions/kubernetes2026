#!/usr/bin/env bash
# LionTech Academy · Kubernetes Lesson 4
# Show the AWS side of your Kubernetes load balancers: each NLB/ALB in your lesson VPC,
# its listeners, its target groups, and the targets inside them (EC2 nodes or Pod IPs) with their health.
#
#   ./show-load-balancers.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
cd "$here/terraform"
region="$(terraform output -raw region)"
vpc_id="$(terraform output -raw vpc_id)"
export AWS_DEFAULT_REGION="$region"

lbs="$(aws elbv2 describe-load-balancers --query "LoadBalancers[?VpcId=='$vpc_id'].LoadBalancerArn" --output text)"
[ -n "$lbs" ] || { echo "No load balancers in $vpc_id yet. Apply a Service of type LoadBalancer or an Ingress."; exit 0; }

for lb in $lbs; do
  aws elbv2 describe-load-balancers --load-balancer-arns "$lb" \
    --query 'LoadBalancers[0].[Type,LoadBalancerName,DNSName,State.Code]' --output text \
    | awk '{printf "\n\033[1;34m%s load balancer %s\033[0m  (%s)\n  http://%s\n", toupper($1), $2, $4, $3}'
  aws elbv2 describe-listeners --load-balancer-arn "$lb" \
    --query 'Listeners[].[Protocol,Port]' --output text | awk '{print "  listener: " $1 " :" $2}'
  for tg in $(aws elbv2 describe-target-groups --load-balancer-arn "$lb" --query 'TargetGroups[].TargetGroupArn' --output text); do
    aws elbv2 describe-target-groups --target-group-arns "$tg" \
      --query 'TargetGroups[0].[TargetGroupName,TargetType,Port,HealthCheckPath]' --output text \
      | awk '{print "  target group " $1 "  (targets: " $2 ", port " $3 ", health check " $4 ")"}'
    aws elbv2 describe-target-health --target-group-arn "$tg" \
      --query 'TargetHealthDescriptions[].[Target.Id,Target.Port,Target.AvailabilityZone,TargetHealth.State]' --output text \
      | while read -r id port az state; do
          name=""
          case "$id" in i-*) name="$(aws ec2 describe-instances --instance-ids "$id" --query 'Reservations[0].Instances[0].PrivateIpAddress' --output text) (EC2 node)";; *) name="(Pod IP)";; esac
          printf '      %-22s :%-6s %-12s %-10s %s\n' "$id" "$port" "$az" "$state" "$name"
        done
  done
done
