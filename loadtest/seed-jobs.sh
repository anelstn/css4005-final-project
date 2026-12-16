#!/usr/bin/env bash
# Seeds a few campus job postings through the ALB.
set -euo pipefail
ALB=${1:?alb dns}
for j in "Library assistant|10 h/week, main library" "Lab TA: Cloud Infrastructure|grade labs, 6 h/week" \
         "IT helpdesk|evening shifts" "Dorm reception|weekends" "Research assistant: data pipelines|remote-friendly"; do
  curl -sk -X POST "https://$ALB/api/items" -H 'content-type: application/json' \
    -d "{\"title\":\"${j%%|*}\",\"description\":\"${j#*|}\"}"; echo
done