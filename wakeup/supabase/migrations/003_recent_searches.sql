-- Migration: 003_recent_searches.sql

-- 1. Create the table
CREATE TABLE public.recent_searches (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    place_id TEXT NOT NULL,
    main_text TEXT NOT NULL,
    secondary_text TEXT,
    distance_meters DOUBLE PRECISION,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 2. Index for fast lookup
CREATE INDEX idx_recent_searches_user_id ON public.recent_searches(user_id);

-- 3. RLS Policies
ALTER TABLE public.recent_searches ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can view their own recent searches"
    ON public.recent_searches FOR SELECT
    USING (auth.uid() = user_id);

CREATE POLICY "Users can insert their own recent searches"
    ON public.recent_searches FOR INSERT
    WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can delete their own recent searches"
    ON public.recent_searches FOR DELETE
    USING (auth.uid() = user_id);

-- 4. RPC to add a search and enforce atomic 3-item FIFO limit strictly
CREATE OR REPLACE FUNCTION public.add_recent_search(
    p_place_id TEXT,
    p_main_text TEXT,
    p_secondary_text TEXT DEFAULT NULL,
    p_distance_meters DOUBLE PRECISION DEFAULT NULL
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

    -- Delete exactly this place if it already exists to avoid duplicates keeping it fresh
    DELETE FROM public.recent_searches
    WHERE user_id = v_user_id AND place_id = p_place_id;

    -- Insert the new search record on top
    INSERT INTO public.recent_searches (user_id, place_id, main_text, secondary_text, distance_meters)
    VALUES (v_user_id, p_place_id, p_main_text, p_secondary_text, p_distance_meters);

    -- Enforce the rolling window of 3 items max.
    -- We delete all rows for this user EXCEPT the 3 newest ones.
    DELETE FROM public.recent_searches
    WHERE user_id = v_user_id
      AND id NOT IN (
          SELECT id 
          FROM public.recent_searches 
          WHERE user_id = v_user_id 
          ORDER BY created_at DESC 
          LIMIT 3
      );
END;
$$;
