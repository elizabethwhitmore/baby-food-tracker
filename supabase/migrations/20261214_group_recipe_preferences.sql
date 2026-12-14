-- Track recipe batches on their ingredient exposures so Preferences can show
-- the recipe once without hiding individually logged foods.
ALTER TABLE public.food_exposures
  ADD COLUMN IF NOT EXISTS recipe_log_id uuid,
  ADD COLUMN IF NOT EXISTS recipe_name text;

CREATE OR REPLACE FUNCTION public.log_recipe(
  p_recipe_id uuid,
  p_baby_id uuid,
  p_eaten_at date DEFAULT CURRENT_DATE,
  p_preference text DEFAULT NULL::text,
  p_notes text DEFAULT NULL::text
)
RETURNS integer
LANGUAGE plpgsql
SET search_path TO ''
AS $function$
DECLARE
  v_household uuid;
  v_recipe_name text;
  v_count integer;
  v_recipe_log_id uuid := gen_random_uuid();
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Not signed in'; END IF;
  IF p_preference IS NOT NULL AND p_preference NOT IN ('loved', 'liked', 'neutral', 'disliked') THEN
    RAISE EXCEPTION 'Invalid preference';
  END IF;
  IF p_eaten_at IS NULL THEN RAISE EXCEPTION 'Date is required'; END IF;

  SELECT r.household_id, r.name
    INTO v_household, v_recipe_name
  FROM public.recipes r
  WHERE r.id = p_recipe_id;

  IF v_household IS NULL THEN RAISE EXCEPTION 'Recipe not found'; END IF;
  IF NOT public.is_full_household_member(v_household) THEN
    RAISE EXCEPTION 'Not authorized to log this recipe';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.babies b
    WHERE b.id = p_baby_id AND b.household_id = v_household
  ) THEN RAISE EXCEPTION 'Baby does not belong to this household'; END IF;

  INSERT INTO public.food_exposures (
    baby_id, food_id, eaten_at, preference, notes, recorded_by,
    recipe_log_id, recipe_name
  )
  SELECT
    p_baby_id, ri.food_id, p_eaten_at, p_preference,
    NULLIF(btrim(p_notes), ''), auth.uid(), v_recipe_log_id, v_recipe_name
  FROM public.recipe_ingredients ri
  WHERE ri.recipe_id = p_recipe_id;

  GET DIAGNOSTICS v_count = ROW_COUNT;
  IF v_count = 0 THEN RAISE EXCEPTION 'Recipe has no ingredients'; END IF;
  RETURN v_count;
END;
$function$;
