import { NextResponse } from "next/server";
import { getCurrentUser } from "@/lib/auth/session";
import { hasPermission } from "@/lib/auth/permissions";
import { getJobs } from "@/lib/opencue/gateway-client";

const DEPLOY_SHOW = "maintenance";
const DEPLOY_SHOT = "rqd-update";
const DIAGNOSE_SHOT = "rqd-diagnose";
const MAX_JOBS = 50;

/**
 * GET /api/admin/deploy/status
 * Returns recent maintenance/rqd-update jobs with frame stats.
 * Sorted newest-first. Limited to the last MAX_JOBS entries.
 */
export async function GET() {
  const user = await getCurrentUser();
  if (!user) return NextResponse.json({ error: "Unauthorized" }, { status: 401 });
  if (!hasPermission(user.role, "manage_hosts")) {
    return NextResponse.json({ error: "Forbidden" }, { status: 403 });
  }

  try {
    // Jobs in the maintenance show filter to rqd-update shot.
    // Actual OpenCue job name format (Cuebot rewrites it):
    //   maintenance-rqd_update-{user}_{show}_{shot}_{timestamp}_{tag}
    // e.g. maintenance-rqd_update-sysadmin_maintenance_rqd_update_2026_12_04_21_12_fh3060_11
    const { jobs } = await getJobs({ show: DEPLOY_SHOW, includeFinished: true });

    console.log(`[deploy/status] show=${DEPLOY_SHOW} includeFinished=true → ${jobs.length} jobs`);
    if (jobs.length > 0) console.log(`[deploy/status] first job name: "${jobs[0].name}"`);

    // Match both deploy (rqd-update) and diagnose (rqd-diagnose) jobs
    const namePrefixDeploy = `${DEPLOY_SHOW}-${DEPLOY_SHOT.replace('-', '_')}-`;
    const namePrefixDiagnose = `${DEPLOY_SHOW}-${DIAGNOSE_SHOT.replace('-', '_')}-`;
    console.log(`[deploy/status] filtering by prefixes "${namePrefixDeploy}" or "${namePrefixDiagnose}"`);
    const deployJobs = jobs
      .filter((j) => {
        const lower = j.name?.toLowerCase() ?? "";
        return lower.startsWith(namePrefixDeploy) || lower.startsWith(namePrefixDiagnose);
      })
      .sort((a, b) => b.startTime - a.startTime)
      .slice(0, MAX_JOBS)
      .map((j) => ({
        id: j.id,
        name: j.name,
        state: j.state,
        startTime: j.startTime,
        stopTime: j.stopTime,
        succeededFrames: j.succeededFrames,
        deadFrames: j.deadFrames,
        runningFrames: j.runningFrames,
        waitingFrames: j.waitingFrames,
        totalFrames: j.totalFrames,
        isPaused: j.isPaused,
      }));

    console.log(`[deploy/status] deployJobs after filter: ${deployJobs.length}`);
    if (deployJobs.length > 0) console.log(`[deploy/status] first deploy job: "${deployJobs[0].name}"`);

    return NextResponse.json({ jobs: deployJobs });
  } catch (err) {
    console.error("deploy status GET error:", err);
    return NextResponse.json({ error: "Failed to fetch deploy status" }, { status: 500 });
  }
}
