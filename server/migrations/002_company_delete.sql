-- Deleting a company keeps a small marker row (deleted_at set, books gone),
-- so every device signed in to the account learns it was deleted and stops
-- syncing it, rather than uploading it again.
ALTER TABLE companies ADD COLUMN deleted_at TIMESTAMPTZ;
