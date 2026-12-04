#!/usr/bin/env node
/**
 * Snapshot all active jobs and their frames from OpenCue.
 * Outputs JSON to stdout with job summaries and frame details.
 * Run inside the Docker container: docker exec cuesubmit-web node /app/scripts/snapshot-jobs.js
 */

const crypto = require('crypto');

function createJWTToken(userId, expiryHours = 24) {
  const secret = process.env.JWT_SECRET;
  if (!secret) throw new Error('JWT_SECRET not set');
  const header = { alg: 'HS256', typ: 'JWT' };
  const payload = {
    sub: userId,
    exp: Math.floor(Date.now() / 1000) + expiryHours * 3600,
    iat: Math.floor(Date.now() / 1000),
  };
  const headerB64 = Buffer.from(JSON.stringify(header)).toString('base64url');
  const payloadB64 = Buffer.from(JSON.stringify(payload)).toString('base64url');
  const message = `${headerB64}.${payloadB64}`;
  const signature = crypto.createHmac('sha256', secret).update(message).digest('base64url');
  return `${message}.${signature}`;
}

const GATEWAY_URL = process.env.REST_GATEWAY_URL || 'http://127.0.0.1:8448';

async function gatewayCall(iface, method, body = {}) {
  const token = createJWTToken('cuesubmit-server');
  const url = `${GATEWAY_URL}/${iface}/${method}`;
  const res = await fetch(url, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify(body),
  });
  if (!res.ok) throw new Error(`${res.status} ${await res.text()}`);
  return res.json();
}

async function main() {
  // Get all active jobs
  const jobsResult = await gatewayCall('job.JobInterface', 'GetJobs', {
    r: { include_finished: false },
  });

  const rawJobs = jobsResult?.jobs?.jobs || jobsResult?.jobs || [];
  console.error(`Found ${rawJobs.length} active jobs`);

  const results = [];

  for (const job of rawJobs) {
    const jobId = job.id;
    const stats = job.jobStats || {};
    const jobInfo = {
      jobId,
      jobName: job.name || '',
      show: job.show || '',
      state: job.state || '',
      user: job.username || job.user || '',
      totalFrames: stats.totalFrames || 0,
      succeededFrames: stats.succeededFrames || 0,
      deadFrames: stats.deadFrames || 0,
      runningFrames: stats.runningFrames || 0,
      waitingFrames: stats.waitingFrames || 0,
      startTime: job.startTime || '',
      stopTime: job.stopTime || '',
      frames: [],
    };

    // Fetch frames for this job
    try {
      const framesResult = await gatewayCall('job.JobInterface', 'GetFrames', {
        job: { id: jobId },
        req: { page: 1, limit: 10000, include_finished: true },
      });
      const rawFrames = framesResult?.frames?.frames || framesResult?.frames || [];

      for (const f of rawFrames) {
        jobInfo.frames.push({
          frameId: f.id || '',
          name: f.name || '',
          number: f.number ?? '',
          state: f.state || '',
          exitStatus: f.exitStatus ?? '',
          lastResource: f.lastResource || '',
          retryCount: f.retryCount || 0,
          startTime: f.startTime || '',
          stopTime: f.stopTime || '',
          maxRss: f.maxRss || 0,
        });
      }
    } catch (err) {
      console.error(`  Error fetching frames for ${job.name}: ${err.message}`);
    }

    results.push(jobInfo);
    console.error(`  ${job.name}: ${jobInfo.succeededFrames}S ${jobInfo.deadFrames}D ${jobInfo.runningFrames}R ${jobInfo.waitingFrames}W`);
  }

  // Output JSON to stdout
  console.log(JSON.stringify(results, null, 2));
}

main().catch(err => {
  console.error('Fatal:', err);
  process.exit(1);
});
