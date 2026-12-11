# Security Notes

The local demo uses role checks in the Dart API, parameterized SQLite statements, PBKDF2-SHA256 password hashes, hashed bearer sessions, and HMAC-SHA256 hashes for delivery codes.

Delivery codes expire after 5 minutes and allow 5 attempts. A donor can request another code after 60 seconds, up to 3 codes in 15 minutes. The NGO inbox is a simulator stored in the local SQLite database; no SMS is sent. Email verification and SMTP are not configured.

The default OTP pepper is intended for local demonstration only. The project is configured for localhost development and is not ready to expose publicly as a production service. Before any public deployment, configure a private pepper, HTTPS, production secrets, rate limits, database backups, and a real notification provider if required.

Do not put real personal information or secrets in the demo database. It is stored at `backend/data/food_aid.sqlite` on the computer running the Dart server.
