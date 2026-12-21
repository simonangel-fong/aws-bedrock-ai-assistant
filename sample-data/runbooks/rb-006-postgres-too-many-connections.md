# RB-006: PostgreSQL has too many connections

- Service: Amazon RDS for PostgreSQL (`portal-db`)
- Severity: SEV-1 if the patient portal is down, otherwise SEV-2
- Escalate to: Database team

## Symptoms

- The application logs `FATAL: sorry, too many clients already`
- The `DatabaseConnections` metric is flat at its maximum

## Diagnose

1. Count the connections by client and state:

   ```sql
   SELECT usename, application_name, state, count(*)
   FROM pg_stat_activity
   GROUP BY 1, 2, 3
   ORDER BY 4 DESC;
   ```

2. Look for many `idle` or `idle in transaction` sessions from one application.
3. Check whether a recent deploy or scale-out added application instances.

## Fix

1. End idle sessions that are safe to stop: `SELECT pg_terminate_backend(<pid>);`
2. If one application leaks connections, restart it.
3. Confirm that the connection count drops and the application recovers.

Don't start by raising `max_connections`. Each connection uses memory, so it can make the problem worse.

## Prevent

- Connect through RDS Proxy.
- Keep pool size × number of instances below 80% of `max_connections`. The standard pool size is 10.
- Set `idle_in_transaction_session_timeout` to 60 seconds.
- Alarm on `DatabaseConnections` at 80% of the maximum.
