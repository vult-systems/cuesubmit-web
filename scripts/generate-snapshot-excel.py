"""
Generate Excel report from OpenCue job/frame snapshot.
Creates two sheets:
  1. Job Summary - one row per job with frame counts
  2. Frame Details - one row per succeeded/dead frame with timing info
"""
import json
import os
from datetime import datetime, timezone
from openpyxl import Workbook
from openpyxl.styles import Font, PatternFill, Alignment, Border, Side
from openpyxl.utils import get_column_letter

SNAPSHOT_FILE = os.path.join(os.path.dirname(__file__), '..', 'tmp_snapshot.json')
OUTPUT_FILE = os.path.join(os.path.dirname(__file__), '..', 'render_farm_snapshot.xlsx')

# Colors
GREEN_FILL = PatternFill(start_color='C6EFCE', end_color='C6EFCE', fill_type='solid')
RED_FILL = PatternFill(start_color='FFC7CE', end_color='FFC7CE', fill_type='solid')
YELLOW_FILL = PatternFill(start_color='FFEB9C', end_color='FFEB9C', fill_type='solid')
BLUE_FILL = PatternFill(start_color='BDD7EE', end_color='BDD7EE', fill_type='solid')
HEADER_FILL = PatternFill(start_color='4472C4', end_color='4472C4', fill_type='solid')
HEADER_FONT = Font(bold=True, color='FFFFFF', size=11)
THIN_BORDER = Border(
    left=Side(style='thin'), right=Side(style='thin'),
    top=Side(style='thin'), bottom=Side(style='thin')
)

def ts_to_str(ts):
    """Convert Unix timestamp to readable datetime string."""
    if not ts:
        return ''
    try:
        return datetime.fromtimestamp(int(ts), tz=timezone.utc).strftime('%Y-%m-%d %H:%M:%S UTC')
    except (ValueError, OSError):
        return str(ts)

def duration_str(start, stop):
    """Calculate duration between two timestamps."""
    if not start or not stop:
        return ''
    try:
        secs = int(stop) - int(start)
        if secs < 0:
            return ''
        hours, remainder = divmod(secs, 3600)
        minutes, seconds = divmod(remainder, 60)
        if hours > 0:
            return f'{hours}h {minutes}m {seconds}s'
        elif minutes > 0:
            return f'{minutes}m {seconds}s'
        else:
            return f'{seconds}s'
    except (ValueError, TypeError):
        return ''

def parse_job_name(name):
    """Extract show, shot, user from job name like 'thesisii_s26-shot03-mickle_...'"""
    parts = name.split('-')
    # Format: show_semester-shotNN-username_...
    show = parts[0] if parts else name  # e.g., "thesisii_s26"
    shot = parts[1] if len(parts) > 1 else ''  # e.g., "shot03"
    user = parts[2].split('_')[0] if len(parts) > 2 else ''  # e.g., "mickle"
    return show, shot, user

def main():
    with open(SNAPSHOT_FILE, 'r') as f:
        jobs = json.load(f)

    wb = Workbook()

    # ── Sheet 1: Job Summary ──
    ws_jobs = wb.active
    ws_jobs.title = 'Job Summary'

    job_headers = [
        'Job Name', 'Show', 'Shot', 'User', 'State',
        'Total', 'Succeeded', 'Dead', 'Running', 'Waiting',
        'Start Time', 'Job ID'
    ]
    for col, header in enumerate(job_headers, 1):
        cell = ws_jobs.cell(row=1, column=col, value=header)
        cell.font = HEADER_FONT
        cell.fill = HEADER_FILL
        cell.alignment = Alignment(horizontal='center')
        cell.border = THIN_BORDER

    # Sort by show then shot
    jobs_sorted = sorted(jobs, key=lambda j: j['jobName'])

    for row_idx, job in enumerate(jobs_sorted, 2):
        show, shot, user = parse_job_name(job['jobName'])
        values = [
            job['jobName'], show, shot, user or job.get('user', ''),
            job['state'],
            job['totalFrames'], job['succeededFrames'], job['deadFrames'],
            job['runningFrames'], job['waitingFrames'],
            ts_to_str(job.get('startTime')),
            job['jobId']
        ]
        for col, val in enumerate(values, 1):
            cell = ws_jobs.cell(row=row_idx, column=col, value=val)
            cell.border = THIN_BORDER

        # Color the state column
        state_cell = ws_jobs.cell(row=row_idx, column=5)
        if job['state'] == 'FINISHED':
            state_cell.fill = GREEN_FILL
        elif job['deadFrames'] > 0 and job['runningFrames'] == 0 and job['waitingFrames'] == 0:
            state_cell.fill = RED_FILL

        # Color succeeded/dead count cells
        if job['succeededFrames'] > 0:
            ws_jobs.cell(row=row_idx, column=7).fill = GREEN_FILL
        if job['deadFrames'] > 0:
            ws_jobs.cell(row=row_idx, column=8).fill = RED_FILL

    # Auto-width columns
    for col in range(1, len(job_headers) + 1):
        max_len = max(
            len(str(ws_jobs.cell(row=r, column=col).value or ''))
            for r in range(1, ws_jobs.max_row + 1)
        )
        ws_jobs.column_dimensions[get_column_letter(col)].width = min(max_len + 3, 50)

    # Freeze top row
    ws_jobs.freeze_panes = 'A2'

    # ── Sheet 2: Frame Details (Succeeded + Dead only) ──
    ws_frames = wb.create_sheet('Frame Details')

    frame_headers = [
        'Job Name', 'Show', 'Shot', 'User',
        'Frame #', 'Frame Name', 'State', 'Exit Status',
        'Last Resource (Host)', 'Retry Count',
        'Start Time', 'Stop Time', 'Duration',
        'Frame ID'
    ]
    for col, header in enumerate(frame_headers, 1):
        cell = ws_frames.cell(row=1, column=col, value=header)
        cell.font = HEADER_FONT
        cell.fill = HEADER_FILL
        cell.alignment = Alignment(horizontal='center')
        cell.border = THIN_BORDER

    frame_row = 2
    for job in jobs_sorted:
        show, shot, user = parse_job_name(job['jobName'])
        # Sort frames by number so they appear in order
        sorted_frames = sorted(
            [f for f in job.get('frames', []) if f['state'] in ('SUCCEEDED', 'DEAD')],
            key=lambda f: int(f.get('number', 0))
        )
        for frame in sorted_frames:
            duration = duration_str(frame.get('startTime'), frame.get('stopTime'))
            values = [
                job['jobName'], show, shot, user or job.get('user', ''),
                frame.get('number', ''), frame.get('name', ''),
                frame['state'], frame.get('exitStatus', ''),
                frame.get('lastResource', ''),
                frame.get('retryCount', 0),
                ts_to_str(frame.get('startTime')),
                ts_to_str(frame.get('stopTime')),
                duration,
                frame.get('frameId', '')
            ]
            for col, val in enumerate(values, 1):
                cell = ws_frames.cell(row=frame_row, column=col, value=val)
                cell.border = THIN_BORDER

            # Color state
            state_cell = ws_frames.cell(row=frame_row, column=7)
            if frame['state'] == 'SUCCEEDED':
                state_cell.fill = GREEN_FILL
            elif frame['state'] == 'DEAD':
                state_cell.fill = RED_FILL

            frame_row += 1

    # Auto-width
    for col in range(1, len(frame_headers) + 1):
        max_len = max(
            len(str(ws_frames.cell(row=r, column=col).value or ''))
            for r in range(1, max(ws_frames.max_row + 1, 2))
        )
        ws_frames.column_dimensions[get_column_letter(col)].width = min(max_len + 3, 50)

    ws_frames.freeze_panes = 'A2'

    # ── Sheet 3: Per-Job Frame Ranges ──
    ws_ranges = wb.create_sheet('Per-Job Frame Ranges')

    range_headers = [
        'Job Name', 'Show', 'Shot', 'User',
        'Total Frames',
        'Succeeded Count', 'Succeeded Frame #s',
        'Dead Count', 'Dead Frame #s',
        'Running Count', 'Running Frame #s',
        'Waiting Count', 'Waiting Frame #s',
    ]
    for col, header in enumerate(range_headers, 1):
        cell = ws_ranges.cell(row=1, column=col, value=header)
        cell.font = HEADER_FONT
        cell.fill = HEADER_FILL
        cell.alignment = Alignment(horizontal='center', wrap_text=True)
        cell.border = THIN_BORDER

    for row_idx, job in enumerate(jobs_sorted, 2):
        show, shot, user = parse_job_name(job['jobName'])
        frames_by_state = {}
        for f in job.get('frames', []):
            state = f['state']
            num = f.get('number', '?')
            frames_by_state.setdefault(state, []).append(int(num) if str(num).isdigit() else num)

        # Sort frame numbers within each state
        for state in frames_by_state:
            frames_by_state[state].sort(key=lambda x: x if isinstance(x, int) else 0)

        def frame_list_str(nums):
            """Compact frame list: 0-10, 15, 20-25"""
            if not nums:
                return ''
            nums = sorted(set(nums))
            ranges = []
            start = nums[0]
            end = nums[0]
            for n in nums[1:]:
                if n == end + 1:
                    end = n
                else:
                    ranges.append(f'{start}-{end}' if start != end else str(start))
                    start = end = n
            ranges.append(f'{start}-{end}' if start != end else str(start))
            return ', '.join(ranges)

        succ = frames_by_state.get('SUCCEEDED', [])
        dead = frames_by_state.get('DEAD', [])
        running = frames_by_state.get('RUNNING', [])
        waiting = frames_by_state.get('WAITING', [])

        values = [
            job['jobName'], show, shot, user or job.get('user', ''),
            job['totalFrames'],
            len(succ), frame_list_str(succ),
            len(dead), frame_list_str(dead),
            len(running), frame_list_str(running),
            len(waiting), frame_list_str(waiting),
        ]
        for col, val in enumerate(values, 1):
            cell = ws_ranges.cell(row=row_idx, column=col, value=val)
            cell.border = THIN_BORDER
            cell.alignment = Alignment(wrap_text=True)

        # Color counts
        if len(succ) > 0:
            ws_ranges.cell(row=row_idx, column=6).fill = GREEN_FILL
        if len(dead) > 0:
            ws_ranges.cell(row=row_idx, column=8).fill = RED_FILL
        if len(running) > 0:
            ws_ranges.cell(row=row_idx, column=10).fill = BLUE_FILL
        if len(waiting) > 0:
            ws_ranges.cell(row=row_idx, column=12).fill = YELLOW_FILL

    # Auto-width (cap frame list columns wider)
    for col in range(1, len(range_headers) + 1):
        max_len = max(
            len(str(ws_ranges.cell(row=r, column=col).value or ''))
            for r in range(1, max(ws_ranges.max_row + 1, 2))
        )
        ws_ranges.column_dimensions[get_column_letter(col)].width = min(max_len + 3, 60)

    ws_ranges.freeze_panes = 'A2'

    # ── Sheet 3: Summary Stats ──
    ws_stats = wb.create_sheet('Summary')

    total_succeeded = sum(j['succeededFrames'] for j in jobs)
    total_dead = sum(j['deadFrames'] for j in jobs)
    total_running = sum(j['runningFrames'] for j in jobs)
    total_waiting = sum(j['waitingFrames'] for j in jobs)
    total_frames = sum(j['totalFrames'] for j in jobs)

    stats = [
        ('Render Farm Snapshot', ''),
        ('Generated', datetime.now(tz=timezone.utc).strftime('%Y-%m-%d %H:%M:%S UTC')),
        ('', ''),
        ('Active Jobs', len(jobs)),
        ('Total Frames', total_frames),
        ('Succeeded Frames', total_succeeded),
        ('Dead Frames', total_dead),
        ('Running Frames', total_running),
        ('Waiting Frames', total_waiting),
        ('', ''),
        ('Completion %', f'{total_succeeded / total_frames * 100:.1f}%' if total_frames else 'N/A'),
        ('Failure %', f'{total_dead / total_frames * 100:.1f}%' if total_frames else 'N/A'),
    ]

    for row_idx, (label, value) in enumerate(stats, 1):
        cell_a = ws_stats.cell(row=row_idx, column=1, value=label)
        cell_b = ws_stats.cell(row=row_idx, column=2, value=value)
        if row_idx == 1:
            cell_a.font = Font(bold=True, size=14)
        elif label:
            cell_a.font = Font(bold=True)

    ws_stats.column_dimensions['A'].width = 22
    ws_stats.column_dimensions['B'].width = 30

    # Save
    wb.save(OUTPUT_FILE)
    print(f'Excel report saved to: {OUTPUT_FILE}')
    print(f'  {len(jobs)} jobs, {total_frames} total frames')
    print(f'  {total_succeeded} succeeded, {total_dead} dead, {total_running} running, {total_waiting} waiting')

if __name__ == '__main__':
    main()
