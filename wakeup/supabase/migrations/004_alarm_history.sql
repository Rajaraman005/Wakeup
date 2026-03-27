-- Migration: 004_alarm_history.sql

-- 1. Create the table
CREATE TABLE public.alarm_history (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    place_id TEXT NOT NULL,
    name TEXT NOT NULL,
    address TEXT,
    latitude DOUBLE PRECISION NOT NULL,
    longitude DOUBLE PRECISION NOT NULL,
    buffer_minutes INTEGER NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 2. Index for fast lookup by user and recency
CREATE INDEX idx_alarm_history_user_id_created ON public.alarm_history(user_id, created_at DESC);

-- 3. RLS Policies
ALTER TABLE public.alarm_history ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can view their own alarm history"
    ON public.alarm_history FOR SELECT
    USING (auth.uid() = user_id);

CREATE POLICY "Users can insert their own alarm history"
    ON public.alarm_history FOR INSERT
    WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can delete their own alarm history"
    ON public.alarm_history FOR DELETE
    USING (auth.uid() = user_id);

-- 4. RPC to add history with a strict FIFO limit (20 items)
CREATE OR REPLACE FUNCTION public.add_alarm_history(
    p_place_id TEXT,
    p_name TEXT,
    p_address TEXT,
    p_latitude DOUBLE PRECISION,
    p_longitude DOUBLE PRECISION,
    p_buffer_minutes INTEGER
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_user_id UUID;
BEGIN
    -- Get current authenticated user
    v_user_id := auth.uid();
    
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Not authenticated';
    END IF;

    -- Insert the new alarm record
    INSERT INTO public.alarm_history (user_id, place_id, name, address, latitude, longitude, buffer_minutes)
    VALUES (v_user_id, p_place_id, p_name, p_address, p_latitude, p_longitude, p_buffer_minutes);

    -- Enforce the rolling window of 20 items max per user
    DELETE FROM public.alarm_history
    WHERE user_id = v_user_id
      AND id NOT IN (
          SELECT id 
          FROM public.alarm_history 
          WHERE user_id = v_user_id 
          ORDER BY created_at DESC 
          LIMIT 20
      );
END;
$$;
