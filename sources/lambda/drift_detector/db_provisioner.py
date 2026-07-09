"""Database provisioners for RDS IAM user management."""
import logging

import psycopg2
import pymysql

logger = logging.getLogger()


class PostgresProvisioner:
    """Provisions IAM-authenticated users on PostgreSQL RDS."""

    def __init__(self, config):
        self.config = config

    def _connect(self):
        return psycopg2.connect(
            host=self.config["host"],
            port=self.config["port"],
            user=self.config["user"],
            password=self.config["password"],
            database=self.config["database"],
            connect_timeout=10,
        )

    def provision_user(self, username, db_role):
        conn = self._connect()
        conn.autocommit = True
        try:
            with conn.cursor() as cur:
                # Create user if not exists with IAM auth
                cur.execute(
                    "SELECT 1 FROM pg_roles WHERE rolname = %s", (username,)
                )
                if not cur.fetchone():
                    cur.execute(
                        f'CREATE USER "{username}" WITH LOGIN;'
                    )
                # Grant rds_iam role for IAM authentication
                cur.execute(f'GRANT rds_iam TO "{username}";')
                # Grant the application role
                cur.execute(f'GRANT "{db_role}" TO "{username}";')
            return "success"
        except Exception as e:
            logger.error(f"PostgreSQL provision error: {e}")
            return f"error: {str(e)}"
        finally:
            conn.close()

    def deprovision_user(self, username, db_role):
        conn = self._connect()
        conn.autocommit = True
        try:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT 1 FROM pg_roles WHERE rolname = %s", (username,)
                )
                if cur.fetchone():
                    cur.execute(f'REVOKE "{db_role}" FROM "{username}";')
                    cur.execute(f'REVOKE rds_iam FROM "{username}";')
                    # Only drop if user has no other role memberships
                    cur.execute(
                        "SELECT COUNT(*) FROM pg_auth_members WHERE member = "
                        "(SELECT oid FROM pg_roles WHERE rolname = %s)",
                        (username,),
                    )
                    if cur.fetchone()[0] == 0:
                        cur.execute(f'DROP USER IF EXISTS "{username}";')
            return "success"
        except Exception as e:
            logger.error(f"PostgreSQL deprovision error: {e}")
            return f"error: {str(e)}"
        finally:
            conn.close()

    def list_iam_users(self):
        """List all users with rds_iam role granted."""
        conn = self._connect()
        try:
            with conn.cursor() as cur:
                cur.execute("""
                    SELECT r.rolname FROM pg_roles r
                    JOIN pg_auth_members m ON m.member = r.oid
                    JOIN pg_roles g ON g.oid = m.roleid
                    WHERE g.rolname = 'rds_iam'
                """)
                return [row[0] for row in cur.fetchall()]
        finally:
            conn.close()


class MySQLProvisioner:
    """Provisions IAM-authenticated users on MySQL RDS."""

    def __init__(self, config):
        self.config = config

    def _connect(self):
        return pymysql.connect(
            host=self.config["host"],
            port=self.config["port"],
            user=self.config["user"],
            password=self.config["password"],
            database=self.config.get("database", "mysql"),
            connect_timeout=10,
        )

    def provision_user(self, username, db_role):
        conn = self._connect()
        try:
            with conn.cursor() as cur:
                # Create user with IAM auth plugin
                cur.execute(
                    f"CREATE USER IF NOT EXISTS '{username}'@'%%' "
                    f"IDENTIFIED WITH AWSAuthenticationPlugin AS 'RDS';"
                )
                # Grant role
                cur.execute(f"GRANT '{db_role}' TO '{username}'@'%%';")
                cur.execute(f"SET DEFAULT ROLE '{db_role}' TO '{username}'@'%%';")
            conn.commit()
            return "success"
        except Exception as e:
            logger.error(f"MySQL provision error: {e}")
            return f"error: {str(e)}"
        finally:
            conn.close()

    def deprovision_user(self, username, db_role):
        conn = self._connect()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    f"SELECT 1 FROM mysql.user WHERE user = '{username}'"
                )
                if cur.fetchone():
                    cur.execute(f"REVOKE '{db_role}' FROM '{username}'@'%%';")
                    # Drop if no other roles
                    cur.execute(
                        f"SELECT COUNT(*) FROM mysql.role_edges "
                        f"WHERE to_user = '{username}'"
                    )
                    if cur.fetchone()[0] == 0:
                        cur.execute(f"DROP USER IF EXISTS '{username}'@'%%';")
            conn.commit()
            return "success"
        except Exception as e:
            logger.error(f"MySQL deprovision error: {e}")
            return f"error: {str(e)}"
        finally:
            conn.close()

    def list_iam_users(self):
        """List all users with AWSAuthenticationPlugin."""
        conn = self._connect()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT user FROM mysql.user WHERE plugin = 'AWSAuthenticationPlugin'"
                )
                return [row[0] for row in cur.fetchall()]
        finally:
            conn.close()
