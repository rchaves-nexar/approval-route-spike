#!/usr/bin/env bash
# Creates and configures the public throwaway spike repo for getnexar/agentic-data-platform#225. Run by the operator.
# Substitutes the GitHub-hosted runner (operator-confirmed for this personal repo only) into the workflows.
set -euo pipefail
OWNER=rchaves-nexar
NAME=approval-route-spike
REPO="$OWNER/$NAME"
DIR=$(cd "$(dirname "$0")" && pwd)
cd "$DIR"
exec > >(tee -a "$DIR/setup.log") 2>&1

echo "== substitute the runner label"
sed -i 's/__RUNNER__/ubuntu-latest/' .github/workflows/*.yml
if grep -rn '__RUNNER__' .github/workflows; then echo 'ABORT: placeholder left'; exit 1; fi

echo "== create the repo (public, no data)"
git init -q -b main
git add .github setup.sh && git commit -qm "spike: mock review, gate, rerun and make-pr workflows"
gh repo create "$REPO" --public --description "Throwaway spike for an approval-gated required check (no data)" --source . --remote origin --push

echo "== let Actions open PRs (make-pr.yml); keep default token read-only"
gh api -X PUT "repos/$REPO/actions/permissions/workflow" -f default_workflow_permissions=read -F can_approve_pull_request_reviews=true

echo "== environment review-override: you as the required reviewer, self-review prevented, no admin bypass"
uid=$(gh api user --jq .id)
gh api -X PUT "repos/$REPO/environments/review-override" --input - <<EOF
{"prevent_self_review": true, "can_admins_bypass": false, "reviewers": [{"type": "User", "id": $uid}]}
EOF
gh api "repos/$REPO/environments/review-override" --jq '{can_admins_bypass, rules: [.protection_rules[] | {type, prevent_self_review, reviewers: [.reviewers[]?.reviewer.login]}]}'

echo "== ruleset on main: require agentic-review from GitHub Actions (15368), PRs only"
gh api -X POST "repos/$REPO/rulesets" --input - <<'EOF'
{"name": "main-protection", "target": "branch", "enforcement": "active",
 "conditions": {"ref_name": {"include": ["~DEFAULT_BRANCH"], "exclude": []}},
 "rules": [
   {"type": "pull_request", "parameters": {"required_approving_review_count": 0, "dismiss_stale_reviews_on_push": true,
     "require_code_owner_review": false, "require_last_push_approval": false, "required_review_thread_resolution": false}},
   {"type": "required_status_checks", "parameters": {"strict_required_status_checks_policy": false,
     "required_status_checks": [{"context": "agentic-review", "integration_id": 15368}]}}
 ]}
EOF
echo "SETUP-DONE https://github.com/$REPO"
