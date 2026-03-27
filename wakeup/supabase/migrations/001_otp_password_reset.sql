-- ═══════════════════════════════════════════════════════════════════
-- Wake Up — Complete Supabase Database Setup
-- ═══════════════════════════════════════════════════════════════════
--
-- RUN THIS IN: Supabase Dashboard → SQL Editor → New Query → Run
--
-- This script creates EVERYTHING your app needs:
--   1. pgcrypto extension
--   2. profiles table (synced with auth.users)
--   3. Auto-create profile trigger (on signup)
--   4. profiles RLS policies
--   5. password_reset_otps table
--   6. generate_password_reset_otp() RPC function
--   7. verify_otp_and_reset_password() RPC function
--
-- ═══════════════════════════════════════════════════════════════════


-- ─────────────────────────────────────────────────────────────────
-- 1. EXTENSIONS
-- ─────────────────────────────────────────────────────────────────

CREATE EXTENSION IF NOT EXISTS pgcrypto;


-- ─────────────────────────────────────────────────────────────────
-- 2. PROFILES TABLE
-- ─────────────────────────────────────────────────────────────────
-- Stores public user data. Linked 1:1 with auth.users via id.
-- This is the standard Supabase pattern for user profiles.

CREATE TABLE IF NOT EXISTS public.profiles (
  id           uuid        REFERENCES auth.users(id) ON DELETE CASCADE PRIMARY KEY,
  email        text        NOT NULL,
  display_name text,
  avatar_url   text,
  created_at   timestamptz DEFAULT now() NOT NULL,
  updated_at   timestamptz DEFAULT now() NOT NULL
);

-- Index for fast email lookups
CREATE INDEX IF NOT EXISTS idx_profiles_email ON public.profiles (email);

-- Enable RLS
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

-- Policy: Users can read their own profile
DROP POLICY IF EXISTS "Users can view own profile" ON public.profiles;
CREATE POLICY "Users can view own profile"
  ON public.profiles
  FOR SELECT
  USING (auth.uid() = id);

-- Policy: Users can update their own profile
DROP POLICY IF EXISTS "Users can update own profile" ON public.profiles;
CREATE POLICY "Users can update own profile"
  ON public.profiles
  FOR UPDATE
  USING (auth.uid() = id)
  WITH CHECK (auth.uid() = id);

-- Policy: Allow insert from trigger (runs as postgres, bypasses RLS anyway)
-- But also allow authenticated users to insert their own profile
DROP POLICY IF EXISTS "Users can insert own profile" ON public.profiles;
CREATE POLICY "Users can insert own profile"
  ON public.profiles
  FOR INSERT
  WITH CHECK (auth.uid() = id);


-- ─────────────────────────────────────────────────────────────────
-- 3. AUTO-CREATE PROFILE ON SIGNUP (TRIGGER)
-- ─────────────────────────────────────────────────────────────────
-- When a user signs up via Supabase Auth, this trigger
-- automatically creates a row in public.profiles with their
-- email and display_name from user_metadata.

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.profiles (id, email, display_name, avatar_url)
  VALUES (
    NEW.id,
    COALESCE(NEW.email, ''),
    COALESCE(NEW.raw_user_meta_data ->> 'display_name', ''),
    COALESCE(NEW.raw_user_meta_data ->> 'avatar_url', '')
  );
  RETURN NEW;
END;
$$;

-- Drop existing trigger if it exists, then create
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_user();


-- ─────────────────────────────────────────────────────────────────
-- 4. AUTO-UPDATE updated_at TIMESTAMP
-- ─────────────────────────────────────────────────────────────────

CREATE OR REPLACE FUNCTION public.handle_updated_at()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_profile_updated ON public.profiles;
CREATE TRIGGER on_profile_updated
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_updated_at();


-- ─────────────────────────────────────────────────────────────────
-- 5. PASSWORD RESET OTP TABLE
-- ─────────────────────────────────────────────────────────────────

CREATE TABLE IF NOT EXISTS public.password_reset_otps (
  id         uuid        DEFAULT gen_random_uuid() PRIMARY KEY,
  email      text        NOT NULL,
  otp_hash   text        NOT NULL,
  expires_at timestamptz NOT NULL,
  used       boolean     DEFAULT false,
  attempts   int         DEFAULT 0,
  created_at timestamptz DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_password_reset_otps_email
  ON public.password_reset_otps (email);

-- RLS: Block ALL direct access. Only RPC functions (SECURITY DEFINER) can touch this.
ALTER TABLE public.password_reset_otps ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "No direct access" ON public.password_reset_otps;
CREATE POLICY "No direct access"
  ON public.password_reset_otps
  FOR ALL
  USING (false);


-- ─────────────────────────────────────────────────────────────────
-- 6. RPC: generate_password_reset_otp
-- ─────────────────────────────────────────────────────────────────
-- Called from Flutter: supabase.rpc('generate_password_reset_otp', params: {'user_email': '...'})
--
-- 1. Checks if the email exists in auth.users
-- 2. Checks if the email exists in profiles (double validation)
-- 3. Rate-limits: max 3 OTP requests per 15 minutes
-- 4. Generates a 6-digit OTP, stores bcrypt hash
-- 5. Returns the plaintext OTP so the app can email it via Resend

CREATE OR REPLACE FUNCTION public.generate_password_reset_otp(user_email text)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  otp_code       text;
  hashed         text;
  user_exists    boolean;
  recent_count   int;
  clean_email    text;
BEGIN
  clean_email := lower(trim(user_email));

  -- ── Check 1: Email exists in auth.users ──
  SELECT EXISTS (
    SELECT 1 FROM auth.users WHERE email = clean_email
  ) INTO user_exists;

  IF NOT user_exists THEN
    RETURN json_build_object(
      'success', false,
      'error', 'No account found with this email address'
    );
  END IF;

  -- ── Check 2: Email exists in profiles table ──
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE email = clean_email) THEN
    -- Auto-fix: create profile from auth.users if missing
    INSERT INTO public.profiles (id, email, display_name)
    SELECT id, email, COALESCE(raw_user_meta_data ->> 'display_name', '')
    FROM auth.users
    WHERE email = clean_email
    ON CONFLICT (id) DO NOTHING;
  END IF;

  -- ── Check 3: Rate limit — max 3 requests per 15 min ──
  SELECT COUNT(*) INTO recent_count
  FROM public.password_reset_otps
  WHERE email = clean_email
    AND created_at > now() - interval '15 minutes';

  IF recent_count >= 3 THEN
    RETURN json_build_object(
      'success', false,
      'error', 'Too many reset attempts. Please wait 15 minutes before trying again.'
    );
  END IF;

  -- ── Generate 6-digit OTP ──
  otp_code := lpad(floor(random() * 1000000)::text, 6, '0');

  -- ── Hash with bcrypt ──
  hashed := crypt(otp_code, gen_salt('bf'));

  -- ── Invalidate previous OTPs for this email ──
  UPDATE public.password_reset_otps
  SET used = true
  WHERE email = clean_email AND used = false;

  -- ── Store new OTP (10-minute expiry) ──
  INSERT INTO public.password_reset_otps (email, otp_hash, expires_at)
  VALUES (clean_email, hashed, now() + interval '10 minutes');

  -- ── Return plaintext OTP for the app to send via email ──
  RETURN json_build_object('success', true, 'otp', otp_code);
END;
$$;


-- ─────────────────────────────────────────────────────────────────
-- 7. RPC: verify_otp_and_reset_password
-- ─────────────────────────────────────────────────────────────────
-- Called from Flutter after the user enters OTP + new password.
--
-- 1. Finds valid (non-expired, non-used) OTP for the email
-- 2. Checks max 5 verification attempts (brute-force protection)
-- 3. Verifies OTP against bcrypt hash
-- 4. Updates auth.users password
-- 5. Cleans up all OTPs for this email

CREATE OR REPLACE FUNCTION public.verify_otp_and_reset_password(
  user_email   text,
  user_otp     text,
  new_password text
)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  otp_record      record;
  target_user_id  uuid;
  clean_email     text;
BEGIN
  clean_email := lower(trim(user_email));

  -- ── Validate password strength ──
  IF length(new_password) < 6 THEN
    RETURN json_build_object(
      'success', false,
      'error', 'Password must be at least 6 characters'
    );
  END IF;

  -- ── Find the most recent valid OTP ──
  SELECT * INTO otp_record
  FROM public.password_reset_otps
  WHERE email = clean_email
    AND used = false
    AND expires_at > now()
  ORDER BY created_at DESC
  LIMIT 1;

  IF otp_record IS NULL THEN
    RETURN json_build_object(
      'success', false,
      'error', 'OTP has expired or is invalid. Please request a new code.'
    );
  END IF;

  -- ── Brute-force protection: max 5 attempts ──
  IF otp_record.attempts >= 5 THEN
    -- Invalidate the OTP
    UPDATE public.password_reset_otps SET used = true WHERE id = otp_record.id;
    RETURN json_build_object(
      'success', false,
      'error', 'Too many incorrect attempts. Please request a new code.'
    );
  END IF;

  -- ── Increment attempt counter ──
  UPDATE public.password_reset_otps
  SET attempts = attempts + 1
  WHERE id = otp_record.id;

  -- ── Verify OTP against bcrypt hash ──
  IF otp_record.otp_hash != crypt(user_otp, otp_record.otp_hash) THEN
    RETURN json_build_object(
      'success', false,
      'error', 'Invalid code. Please check and try again. '
        || (5 - otp_record.attempts - 1)::text || ' attempts remaining.'
    );
  END IF;

  -- ── Mark OTP as used ──
  UPDATE public.password_reset_otps SET used = true WHERE id = otp_record.id;

  -- ── Find the user in auth.users ──
  SELECT id INTO target_user_id
  FROM auth.users
  WHERE email = clean_email;

  IF target_user_id IS NULL THEN
    RETURN json_build_object('success', false, 'error', 'User not found');
  END IF;

  -- ── Update the password (bcrypt) ──
  UPDATE auth.users
  SET encrypted_password = crypt(new_password, gen_salt('bf'))
  WHERE id = target_user_id;

  -- ── Cleanup: delete ALL OTPs for this email ──
  DELETE FROM public.password_reset_otps WHERE email = clean_email;

  RETURN json_build_object('success', true);
END;
$$;


-- ─────────────────────────────────────────────────────────────────
-- 8. GRANT PERMISSIONS
-- ─────────────────────────────────────────────────────────────────

-- Allow anon + authenticated to call the OTP RPC functions
GRANT EXECUTE ON FUNCTION public.generate_password_reset_otp(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verify_otp_and_reset_password(text, text, text) TO anon, authenticated;

-- Allow anon + authenticated to use the profiles table (RLS handles row-level access)
GRANT SELECT, INSERT, UPDATE ON public.profiles TO anon, authenticated;


-- ─────────────────────────────────────────────────────────────────
-- 9. CLEANUP: Remove expired OTPs (optional scheduled job)
-- ─────────────────────────────────────────────────────────────────
-- You can optionally schedule this via Supabase Cron (pg_cron)
-- to auto-cleanup expired OTPs daily:
--
-- SELECT cron.schedule(
--   'cleanup-expired-otps',
--   '0 3 * * *',  -- Every day at 3 AM
--   $$DELETE FROM public.password_reset_otps WHERE expires_at < now() - interval '1 day'$$
-- );


-- ═══════════════════════════════════════════════════════════════════
-- ✅ SETUP COMPLETE
-- ═══════════════════════════════════════════════════════════════════
-- Tables created: profiles, password_reset_otps
-- Triggers: on_auth_user_created, on_profile_updated
-- RPC functions: generate_password_reset_otp, verify_otp_and_reset_password
-- RLS: Enabled on both tables
-- ═══════════════════════════════════════════════════════════════════
