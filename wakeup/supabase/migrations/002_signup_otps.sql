-- ═══════════════════════════════════════════════════════════════════
-- Custom Signup OTP Flow
-- ═══════════════════════════════════════════════════════════════════
-- Run this in: Supabase Dashboard → SQL Editor → New Query → Run
-- ═══════════════════════════════════════════════════════════════════

-- 1. Create table for storing pending signup OTPs
CREATE TABLE IF NOT EXISTS public.signup_otps (
  id         uuid        DEFAULT gen_random_uuid() PRIMARY KEY,
  email      text        NOT NULL,
  otp_hash   text        NOT NULL,
  expires_at timestamptz NOT NULL,
  used       boolean     DEFAULT false,
  attempts   int         DEFAULT 0,
  created_at timestamptz DEFAULT now()
);

-- Index for fast lookup
CREATE INDEX IF NOT EXISTS idx_signup_otps_email ON public.signup_otps (email);

-- Secure it via RLS
ALTER TABLE public.signup_otps ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "No direct access to signup_otps" ON public.signup_otps;
CREATE POLICY "No direct access to signup_otps"
  ON public.signup_otps
  FOR ALL
  USING (false);

-- ═══════════════════════════════════════════════════════════════════
-- RPC: generate_signup_otp
-- ═══════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION public.generate_signup_otp(user_email text)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  otp_code     text;
  hashed       text;
  user_exists  boolean;
  clean_email  text;
BEGIN
  clean_email := lower(trim(user_email));

  -- 1. Ensure the email doesn't already exist in auth.users
  SELECT EXISTS (
    SELECT 1 FROM auth.users WHERE email = clean_email
  ) INTO user_exists;

  IF user_exists THEN
    RETURN json_build_object('success', false, 'error', 'An account with this email already exists');
  END IF;

  -- 2. Generate 6-digit OTP
  otp_code := lpad(floor(random() * 1000000)::text, 6, '0');
  hashed := crypt(otp_code, gen_salt('bf'));

  -- 3. Clear pending OTPs for this email to prevent spam
  DELETE FROM public.signup_otps WHERE email = clean_email;

  -- 4. Insert new OTP
  INSERT INTO public.signup_otps (email, otp_hash, expires_at)
  VALUES (clean_email, hashed, now() + interval '10 minutes');

  RETURN json_build_object('success', true, 'otp', otp_code);
END;
$$;

-- ═══════════════════════════════════════════════════════════════════
-- RPC: verify_signup_otp
-- ═══════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION public.verify_signup_otp(user_email text, user_otp text)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  otp_record  record;
  clean_email text;
BEGIN
  clean_email := lower(trim(user_email));

  SELECT * INTO otp_record
  FROM public.signup_otps
  WHERE email = clean_email
    AND used = false
    AND expires_at > now()
  ORDER BY created_at DESC
  LIMIT 1;

  IF otp_record IS NULL THEN
    RETURN json_build_object('success', false, 'error', 'OTP has expired or is invalid');
  END IF;

  IF otp_record.attempts >= 5 THEN
    UPDATE public.signup_otps SET used = true WHERE id = otp_record.id;
    RETURN json_build_object('success', false, 'error', 'Too many incorrect attempts');
  END IF;

  UPDATE public.signup_otps
  SET attempts = attempts + 1
  WHERE id = otp_record.id;

  IF otp_record.otp_hash != crypt(user_otp, otp_record.otp_hash) THEN
    RETURN json_build_object('success', false, 'error', 'Invalid code');
  END IF;

  -- Mark as used
  UPDATE public.signup_otps SET used = true WHERE id = otp_record.id;

  RETURN json_build_object('success', true);
END;
$$;

-- Grant execution to anon (because they aren't logged in during signup)
GRANT EXECUTE ON FUNCTION public.generate_signup_otp(text) TO anon;
GRANT EXECUTE ON FUNCTION public.verify_signup_otp(text, text) TO anon;
