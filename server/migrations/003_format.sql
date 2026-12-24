-- The format of the app's data in each copy of the books. Apps from before
-- this was sent use format 1. A company never goes back to an older format:
-- an older app would silently drop what it doesn't know about.
ALTER TABLE companies ADD COLUMN format INTEGER NOT NULL DEFAULT 1;
ALTER TABLE snapshots ADD COLUMN format INTEGER NOT NULL DEFAULT 1;
