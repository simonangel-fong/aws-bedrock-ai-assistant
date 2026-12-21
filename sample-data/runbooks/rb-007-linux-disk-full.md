# RB-007: Linux disk is full but du doesn't show why

- Service: Linux servers
- Severity: SEV-2
- Escalate to: Platform on-call

## Symptoms

- `df -h` shows 100% used
- `du` finds much less data than `df` reports

## Cause

Most often, a running process still holds a deleted file open, so its space isn't released.

## Diagnose

1. Find deleted files that are still open: `sudo lsof +L1`
2. If there are none, check:
   - inode usage: `df -i`
   - directories that `du` couldn't read: run it again with `sudo`
   - files hidden under a mount point

## Fix

1. Restart or reload the process that holds the file. The space is freed immediately.
2. If the process can't be restarted, truncate the file: `sudo truncate -s 0 /proc/<pid>/fd/<n>`
3. Confirm with `df -h`.

Don't delete audit logs under `/var/log/audit` to free space.

## Prevent

- Configure `logrotate` so the process reopens its log files after rotation.
- Alert at 80% disk usage.
