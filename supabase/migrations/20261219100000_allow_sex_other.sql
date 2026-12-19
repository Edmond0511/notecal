-- The goals wizard offers "other", which the original constraint rejected.
ALTER TABLE user_goals DROP CONSTRAINT IF EXISTS user_goals_sex_check;
ALTER TABLE user_goals ADD CONSTRAINT user_goals_sex_check CHECK (sex IN ('male', 'female', 'other'));
