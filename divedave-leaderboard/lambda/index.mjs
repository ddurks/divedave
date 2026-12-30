import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { DynamoDBClient } from "@aws-sdk/client-dynamodb";
import { PublishCommand, SNSClient } from "@aws-sdk/client-sns";
import {
  DeleteCommand,
  DynamoDBDocumentClient,
  GetCommand,
  PutCommand,
  QueryCommand,
  UpdateCommand,
} from "@aws-sdk/lib-dynamodb";
import { isBlockedName } from "./blocklist.mjs";

const TABLE = process.env.TABLE_NAME;
const SECRET = process.env.LEADERBOARD_SECRET;
const REPORT_TOPIC = process.env.REPORT_TOPIC_ARN;
const TOP_N = 10;
const NAME_PATTERN = /^[A-Za-z0-9 _.-]{1,10}$/;
const MAX_STREAK = 500;
// 3 judges × 10 points is the hard per-dive maximum in DiveScorer.
const MAX_SCORE_PER_DIVE = 30;
const TS_SKEW_SECONDS = 300;
const RATE_LIMIT_PER_HOUR = 10;
const REPORTS_PER_NETWORK_PER_DAY = 5;
const REPORT_EMAILS_PER_DAY = 20;
const DAY_SECONDS = 86400;
const PLATFORMS = ["web", "ios"];

const ddb = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const sns = new SNSClient({});
const page = readFileSync(new URL("./page.html", import.meta.url), "utf8");
const STATIC_FILES = Object.fromEntries(
  Object.entries({
    "/font.woff2": { file: "DrawvidHandwriting.woff2", type: "font/woff2" },
    "/font.ttf": { file: "DrawvidHandwriting.ttf", type: "font/ttf" },
    "/favicon.ico": { file: "daveicon.ico", type: "image/x-icon" },
    "/cover.png": { file: "cover.png", type: "image/png" },
    "/clouds.png": { file: "clouds.png", type: "image/png" },
    "/bird.png": { file: "bird.png", type: "image/png" },
  }).map(([route, { file, type }]) => [
    route,
    { type, body: readFileSync(new URL(`./${file}`, import.meta.url)).toString("base64") },
  ]),
);

export async function handler(event) {
  const rawMethod = event.requestContext.http.method;
  const method = rawMethod === "HEAD" ? "GET" : rawMethod;
  const path = event.rawPath.replace(/\/+$/, "") || "/";
  if (method === "GET" && path === "/") {
    return {
      statusCode: 200,
      headers: { "content-type": "text/html; charset=utf-8" },
      body: page,
    };
  }
  const staticFile = STATIC_FILES[path];
  if (method === "GET" && staticFile) {
    return {
      statusCode: 200,
      headers: { "content-type": staticFile.type, "cache-control": "public, max-age=86400" },
      body: staticFile.body,
      isBase64Encoded: true,
    };
  }
  if (method === "GET" && path === "/top") {
    return json(200, await topLists());
  }
  if (method === "POST" && path === "/score") {
    return submitScore(event);
  }
  if (method === "POST" && path === "/report") {
    return reportName(event);
  }
  return json(404, { ok: false, error: "not_found" });
}

function json(statusCode, body) {
  return {
    statusCode,
    headers: { "content-type": "application/json" },
    body: JSON.stringify(body),
  };
}

async function topLists() {
  const [web, ios] = await Promise.all(PLATFORMS.map(topFor));
  return { web, ios };
}

async function topFor(platform) {
  const rows = await topRows(platform);
  return rows.map(({ name, score, ts }) => ({ name, score, ts }));
}

async function topRows(platform) {
  const result = await ddb.send(
    new QueryCommand({
      TableName: TABLE,
      KeyConditionExpression: "pk = :platform",
      ExpressionAttributeValues: { ":platform": platform },
      ScanIndexForward: false,
      Limit: TOP_N,
    }),
  );
  return result.Items;
}

function parseBody(event) {
  try {
    return JSON.parse(
      event.isBase64Encoded
        ? Buffer.from(event.body, "base64").toString()
        : event.body,
    );
  } catch {
    return undefined;
  }
}

async function reportName(event) {
  const { platform, name, score } = parseBody(event) ?? {};
  if (!PLATFORMS.includes(platform)) {
    return json(400, { ok: false, error: "bad_platform" });
  }
  const now = Math.floor(Date.now() / 1000);
  const reporter = `report#${networkOf(viewerIp(event))}`;
  if (!(await underDailyLimit(reporter, REPORTS_PER_NETWORK_PER_DAY, now))) {
    return json(429, { ok: false, error: "rate_limited" });
  }
  const rows = await topRows(platform);
  const row = rows.find((item) => item.name === name && item.score === score);
  if (!row) {
    return json(404, { ok: false, error: "not_on_board" });
  }

  const key = { pk: "report", sk: `${platform}#${row.sk}` };
  const existing = await ddb.send(new GetCommand({ TableName: TABLE, Key: key }));
  if (!existing.Item) {
    if (!(await underDailyLimit("report-emails", REPORT_EMAILS_PER_DAY, now))) {
      return json(429, { ok: false, error: "rate_limited" });
    }
    // Email before saving: a failed email then gets retried by the next report.
    await sns.send(
      new PublishCommand({
        TopicArn: REPORT_TOPIC,
        Subject: "Dive Dave: leaderboard name reported",
        Message: [
          `Name: ${name}`,
          `Board: ${platform}, score ${score}`,
          "",
          "To remove it:",
          `aws dynamodb delete-item --region us-east-1 --table-name ${TABLE} --key '${JSON.stringify({ pk: { S: platform }, sk: { S: row.sk } })}'`,
        ].join("\n"),
      }),
    );
    await ddb.send(
      new PutCommand({ TableName: TABLE, Item: { ...key, name, score, ts: now } }),
    );
  }
  return json(200, { ok: true });
}

async function submitScore(event) {
  const body = parseBody(event);
  if (body === undefined) {
    return json(400, { ok: false, error: "bad_json" });
  }
  const { platform, name, score, streak, ts, sig } = body ?? {};

  if (!PLATFORMS.includes(platform)) {
    return json(400, { ok: false, error: "bad_platform" });
  }
  if (typeof name !== "string" || !NAME_PATTERN.test(name)) {
    return json(400, { ok: false, error: "bad_name" });
  }
  if (isBlockedName(name)) {
    return json(200, { ok: false, error: "blocked_name" });
  }
  if (!Number.isInteger(streak) || streak < 1 || streak > MAX_STREAK) {
    return json(400, { ok: false, error: "bad_streak" });
  }
  if (!Number.isInteger(score) || score < 1 || score > streak * MAX_SCORE_PER_DIVE) {
    return json(400, { ok: false, error: "bad_score" });
  }
  const now = Math.floor(Date.now() / 1000);
  if (!Number.isInteger(ts) || Math.abs(now - ts) > TS_SKEW_SECONDS) {
    return json(400, { ok: false, error: "bad_timestamp" });
  }
  const expected = createHash("sha256")
    .update(`${platform}|${name}|${score}|${streak}|${ts}|${SECRET}`)
    .digest("hex");
  if (sig !== expected) {
    return json(403, { ok: false, error: "bad_signature" });
  }

  if (!(await underRateLimit(viewerIp(event), now))) {
    return json(429, { ok: false, error: "rate_limited" });
  }

  const top = await topFor(platform);
  if (top.length >= TOP_N && score <= top[top.length - 1].score) {
    return json(200, { ok: false, error: "below_top_10" });
  }

  const sk = [
    String(score).padStart(6, "0"),
    Date.now(),
    Math.random().toString(16).slice(2, 6),
  ].join("#");
  await ddb.send(
    new PutCommand({
      TableName: TABLE,
      Item: { pk: platform, sk, name, score, ts: now },
    }),
  );

  const fresh = await ddb.send(
    new QueryCommand({
      TableName: TABLE,
      KeyConditionExpression: "pk = :platform",
      ExpressionAttributeValues: { ":platform": platform },
      ScanIndexForward: false,
      Limit: TOP_N * 2,
    }),
  );
  await Promise.all(
    fresh.Items.slice(TOP_N).map((item) =>
      ddb.send(
        new DeleteCommand({ TableName: TABLE, Key: { pk: item.pk, sk: item.sk } }),
      ),
    ),
  );
  const rank = fresh.Items.findIndex((item) => item.sk === sk) + 1;
  return json(200, { ok: true, rank });
}

// Behind CloudFront, sourceIp is an edge server shared by many players, and
// x-forwarded-for can be faked. viewer-ip.js overwrites x-viewer-ip at the edge.
function viewerIp(event) {
  return event.headers["x-viewer-ip"] ?? event.requestContext.http.sourceIp;
}

// One IPv6 customer controls a whole /64, so limiting single addresses is no limit.
function networkOf(ip) {
  if (!ip.includes(":")) return ip;
  const [head, tail = ""] = ip.split("::");
  const headGroups = head.split(":").filter(Boolean);
  const tailGroups = tail.split(":").filter(Boolean);
  const zeros = Array(8 - headGroups.length - tailGroups.length).fill("0");
  return [...headGroups, ...zeros, ...tailGroups].slice(0, 4).join(":");
}

async function underDailyLimit(key, limit, now) {
  const day = Math.floor(now / DAY_SECONDS);
  const { Attributes } = await ddb.send(
    new UpdateCommand({
      TableName: TABLE,
      Key: { pk: `rl#${key}#${day}`, sk: "rl" },
      UpdateExpression: "SET expires = :expires ADD #count :one",
      ExpressionAttributeNames: { "#count": "count" },
      ExpressionAttributeValues: { ":expires": (day + 1) * DAY_SECONDS, ":one": 1 },
      ReturnValues: "UPDATED_NEW",
    }),
  );
  return Attributes.count <= limit;
}

async function underRateLimit(ip, now) {
  const key = { pk: `rl#${ip}`, sk: "rl" };
  const existing = (await ddb.send(new GetCommand({ TableName: TABLE, Key: key })))
    .Item;
  if (!existing || existing.expires <= now) {
    await ddb.send(
      new PutCommand({
        TableName: TABLE,
        Item: { ...key, count: 1, expires: now + 3600 },
      }),
    );
    return true;
  }
  if (existing.count >= RATE_LIMIT_PER_HOUR) {
    return false;
  }
  await ddb.send(
    new PutCommand({
      TableName: TABLE,
      Item: { ...existing, count: existing.count + 1 },
    }),
  );
  return true;
}
