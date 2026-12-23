-- A short name shown in place of a long typed entry. Null for entries without one, including all older rows.
ALTER TABLE food_entries ADD COLUMN IF NOT EXISTS meal_name TEXT;
