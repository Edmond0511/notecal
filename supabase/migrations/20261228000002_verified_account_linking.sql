CREATE OR REPLACE FUNCTION public.keep_verified_sign_in_methods()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
  -- Update the user before deleting sessions: a password sign-in in progress
  -- locks this row, so its session is either refused or deleted below.
  UPDATE auth.users u
  SET encrypted_password = NULL,
      recovery_token = '',
      recovery_sent_at = NULL,
      email_change = '',
      email_change_token_current = '',
      email_change_token_new = '',
      email_change_sent_at = NULL,
      email_change_confirm_status = 0,
      reauthentication_token = '',
      reauthentication_sent_at = NULL
  WHERE u.id = NEW.user_id
    AND lower(u.email) = lower(NEW.email)
    AND (
      u.encrypted_password <> ''
      OR EXISTS (
        SELECT 1 FROM auth.identities i
        WHERE i.user_id = NEW.user_id AND i.id <> NEW.id
      )
    );

  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  DELETE FROM auth.identities i
  WHERE i.user_id = NEW.user_id
    AND i.id <> NEW.id
    AND (
      i.provider NOT IN ('google', 'apple')
      OR lower(i.email) IS DISTINCT FROM lower(NEW.email)
    );

  DELETE FROM auth.sessions WHERE user_id = NEW.user_id;
  DELETE FROM auth.mfa_factors WHERE user_id = NEW.user_id;
  DELETE FROM auth.one_time_tokens
  WHERE user_id = NEW.user_id
    AND token_type IN (
      'recovery_token',
      'email_change_token_current',
      'email_change_token_new',
      'reauthentication_token'
    );

  RETURN NULL;
END;
$function$;

REVOKE ALL ON FUNCTION public.keep_verified_sign_in_methods() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE TRIGGER on_auth_identity_linked
  AFTER INSERT ON auth.identities
  FOR EACH ROW
  WHEN (NEW.provider IN ('google', 'apple'))
  EXECUTE FUNCTION public.keep_verified_sign_in_methods();
