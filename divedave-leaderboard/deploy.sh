#!/usr/bin/env bash
#
# Idempotent deploy for the divedave leaderboard backend: DynamoDB table,
# IAM role, Lambda function, and public function URL. Safe to re-run; the
# usual update path only re-zips and updates the function code.
#
# Prereqs: AWS CLI v2 configured with credentials allowed to manage
#   dynamodb, iam, lambda, and logs in the account; npm.
#
# Usage: ./deploy.sh   (run from anywhere; paths resolve relative to this script)
#   REPORT_EMAIL=you@example.com ./deploy.sh   also emails name reports there
#   (once; AWS sends a confirmation link first)
set -euo pipefail

NAME="divedave-leaderboard"
REGION="us-east-1"
# Mirrors LEADERBOARD_SECRET (web Constants.js) / Game.leaderboardSecret (iOS
# Constants.swift) — all three must match for request signing to validate.
SECRET="98b13b72c3f9ecf7a7c5ea69b9fdf7b1"
CORS='AllowOrigins=["https://divedave.drawvid.com","http://localhost:8000"],AllowMethods=["GET","POST"],AllowHeaders=["content-type"],MaxAge=86400'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

if ! aws dynamodb describe-table --table-name "$NAME" --region "$REGION" >/dev/null 2>&1; then
  echo "Creating DynamoDB table $NAME ..."
  aws dynamodb create-table \
    --table-name "$NAME" \
    --attribute-definitions AttributeName=pk,AttributeType=S AttributeName=sk,AttributeType=S \
    --key-schema AttributeName=pk,KeyType=HASH AttributeName=sk,KeyType=RANGE \
    --billing-mode PAY_PER_REQUEST \
    --region "$REGION" >/dev/null
  aws dynamodb wait table-exists --table-name "$NAME" --region "$REGION"
fi

TTL_STATUS="$(aws dynamodb describe-time-to-live --table-name "$NAME" --region "$REGION" \
  --query 'TimeToLiveDescription.TimeToLiveStatus' --output text)"
if [ "$TTL_STATUS" != "ENABLED" ] && [ "$TTL_STATUS" != "ENABLING" ]; then
  echo "Enabling TTL on rate-limit items ..."
  aws dynamodb update-time-to-live --table-name "$NAME" \
    --time-to-live-specification "Enabled=true,AttributeName=expires" \
    --region "$REGION" >/dev/null
fi

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
ROLE_ARN="arn:aws:iam::${ACCOUNT_ID}:role/${NAME}"
if ! aws iam get-role --role-name "$NAME" >/dev/null 2>&1; then
  echo "Creating IAM role $NAME ..."
  aws iam create-role --role-name "$NAME" --assume-role-policy-document '{
    "Version": "2012-10-17",
    "Statement": [{
      "Effect": "Allow",
      "Principal": {"Service": "lambda.amazonaws.com"},
      "Action": "sts:AssumeRole"
    }]
  }' >/dev/null
  aws iam attach-role-policy --role-name "$NAME" \
    --policy-arn arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole
  echo "Waiting for IAM propagation ..."
  sleep 12
fi
TOPIC_ARN="$(aws sns create-topic --name "$NAME-reports" --region "$REGION" \
  --query TopicArn --output text)"
if [ -n "${REPORT_EMAIL:-}" ]; then
  aws sns subscribe --topic-arn "$TOPIC_ARN" --protocol email \
    --notification-endpoint "$REPORT_EMAIL" --region "$REGION" >/dev/null
fi
aws iam put-role-policy --role-name "$NAME" --policy-name reports --policy-document '{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Action": "sns:Publish",
    "Resource": "'"$TOPIC_ARN"'"
  }]
}'
aws iam put-role-policy --role-name "$NAME" --policy-name dynamo --policy-document '{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Action": ["dynamodb:Query", "dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:DeleteItem"],
    "Resource": "arn:aws:dynamodb:'"$REGION"':'"$ACCOUNT_ID"':table/'"$NAME"'"
  }]
}'

echo "Installing lambda dependencies ..."
(cd lambda && npm install --omit=dev --ignore-scripts --no-audit --no-fund)

echo "Zipping lambda ..."
rm -f function.zip
(cd lambda && zip -q -r ../function.zip .)

if aws lambda get-function --function-name "$NAME" --region "$REGION" >/dev/null 2>&1; then
  echo "Updating function code ..."
  aws lambda update-function-code --function-name "$NAME" \
    --zip-file "fileb://function.zip" --region "$REGION" >/dev/null
  aws lambda wait function-updated --function-name "$NAME" --region "$REGION"
  aws lambda update-function-configuration --function-name "$NAME" \
    --environment "Variables={TABLE_NAME=$NAME,LEADERBOARD_SECRET=$SECRET,REPORT_TOPIC_ARN=$TOPIC_ARN}" \
    --region "$REGION" >/dev/null
  aws lambda wait function-updated --function-name "$NAME" --region "$REGION"
else
  echo "Creating function $NAME ..."
  aws lambda create-function --function-name "$NAME" \
    --runtime nodejs22.x \
    --handler index.handler \
    --role "$ROLE_ARN" \
    --zip-file "fileb://function.zip" \
    --timeout 5 \
    --memory-size 128 \
    --environment "Variables={TABLE_NAME=$NAME,LEADERBOARD_SECRET=$SECRET,REPORT_TOPIC_ARN=$TOPIC_ARN}" \
    --region "$REGION" >/dev/null
  aws lambda wait function-active --function-name "$NAME" --region "$REGION"
fi

if ! aws lambda get-function-url-config --function-name "$NAME" --region "$REGION" >/dev/null 2>&1; then
  echo "Creating function URL ..."
  aws lambda create-function-url-config --function-name "$NAME" \
    --auth-type NONE --cors "$CORS" --region "$REGION" >/dev/null
  aws lambda add-permission --function-name "$NAME" \
    --statement-id FunctionURLAllowPublicAccess \
    --action lambda:InvokeFunctionUrl \
    --principal '*' \
    --function-url-auth-type NONE \
    --region "$REGION" >/dev/null
  # Since Oct 2025 function URLs also need public lambda:InvokeFunction
  # (scoped to URL invokes). --invoked-via-function-url needs AWS CLI ≥ 2.28.
  aws lambda add-permission --function-name "$NAME" \
    --statement-id FunctionURLInvokeAllowPublicAccess \
    --action lambda:InvokeFunction \
    --principal '*' \
    --invoked-via-function-url \
    --region "$REGION" >/dev/null
fi

# Hard throughput/cost ceiling regardless of traffic. Must comfortably exceed
# one page view's parallel asset requests (~7) or browsers see Lambda 429s.
aws lambda put-function-concurrency --function-name "$NAME" \
  --reserved-concurrent-executions 10 --region "$REGION" >/dev/null

aws logs put-retention-policy --log-group-name "/aws/lambda/$NAME" \
  --retention-in-days 14 --region "$REGION" 2>/dev/null \
  || echo "(log group appears after the first invoke; re-run to set retention)"

URL="$(aws lambda get-function-url-config --function-name "$NAME" --region "$REGION" \
  --query FunctionUrl --output text)"
echo ""
echo "Function URL: ${URL%/}"
echo "Paste it (no trailing slash) into LEADERBOARD_URL (divedave-web/src/util/Constants.js)"
echo "and Game.leaderboardURL (divedave-ios/divedave Shared/Util/Constants.swift)."
