---

### 2. Archivo `schema.sql`

```sql
-- ============================================================================
-- Asamblea UAM Lerma — PostgreSQL Schema, RLS Policies & Secret Ballot RPC
-- ============================================================================

-- 1. EXTENSIONS
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- 2. TABLES

-- Authorized assembly administrators (can open/close motions, cannot alter votes)
CREATE TABLE IF NOT EXISTS public.admins (
  user_id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Assembly motions / agenda items
CREATE TABLE IF NOT EXISTS public.motions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title TEXT NOT NULL CHECK (char_length(trim(title)) > 0),
  description TEXT,
  options JSONB NOT NULL DEFAULT '["A favor", "En contra", "Abstención"]'::jsonb,
  is_open BOOLEAN NOT NULL DEFAULT TRUE,
  created_by UUID REFERENCES auth.users(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  closed_at TIMESTAMPTZ
);

-- Participation ledger (tracks quorum & prevents double voting; NO link to ballot choice)
CREATE TABLE IF NOT EXISTS public.vote_receipts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  motion_id UUID NOT NULL REFERENCES public.motions(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  voted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (motion_id, user_id)
);

-- Anonymous ballot box (NO user_id, NO foreign key to vote_receipts)
CREATE TABLE IF NOT EXISTS public.ballots (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  motion_id UUID NOT NULL REFERENCES public.motions(id) ON DELETE CASCADE,
  choice TEXT NOT NULL CHECK (char_length(trim(choice)) > 0),
  cast_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 3. ROW-LEVEL SECURITY (RLS)

ALTER TABLE public.admins ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.motions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.vote_receipts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ballots ENABLE ROW LEVEL SECURITY;

-- Admins: users can only check their own admin status
CREATE POLICY "Users can read own admin flag"
  ON public.admins FOR SELECT
  TO authenticated
  USING (auth.uid() = user_id);

-- Motions: any authenticated student can view motions; only admins can create/update
CREATE POLICY "Authenticated users can view motions"
  ON public.motions FOR SELECT
  TO authenticated
  USING (TRUE);

CREATE POLICY "Admins can insert motions"
  ON public.motions FOR INSERT
  TO authenticated
  WITH CHECK (EXISTS (SELECT 1 FROM public.admins WHERE user_id = auth.uid()));

CREATE POLICY "Admins can update motions"
  ON public.motions FOR UPDATE
  TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admins WHERE user_id = auth.uid()));

-- Vote Receipts: students can only read their own receipt; NO direct INSERT/UPDATE/DELETE
CREATE POLICY "Users can view own vote receipts"
  ON public.vote_receipts FOR SELECT
  TO authenticated
  USING (auth.uid() = user_id);

-- Ballots: readable for public tallying; NO direct INSERT/UPDATE/DELETE policies
CREATE POLICY "Authenticated users can read anonymized ballots"
  ON public.ballots FOR SELECT
  TO authenticated
  USING (TRUE);

-- 4. INSTITUTIONAL EMAIL GATEKEEPER (AUTH TRIGGER)

CREATE OR REPLACE FUNCTION public.enforce_uam_lerma_email()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.email IS NULL OR NEW.email !~ '^[0-9]{10}@correo\.ler\.uam\.mx$' THEN
    RAISE EXCEPTION 'Acceso restringido: se requiere correo institucional de 10 dígitos (@correo.ler.uam.mx).';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_enforce_uam_lerma_email ON auth.users;
CREATE TRIGGER trg_enforce_uam_lerma_email
  BEFORE INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.enforce_uam_lerma_email();

-- 5. ATOMIC SECRET BALLOT RPC FUNCTION

CREATE OR REPLACE FUNCTION public.cast_secret_vote(
  p_motion_id UUID,
  p_choice TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_user_id UUID := auth.uid();
  v_email TEXT := auth.jwt() ->> 'email';
  v_is_open BOOLEAN;
  v_valid_option BOOLEAN;
BEGIN
  -- Verify authenticated institutional session
  IF v_user_id IS NULL OR v_email IS NULL OR v_email !~ '^[0-9]{10}@correo\.ler\.uam\.mx$' THEN
    RAISE EXCEPTION 'Sesión institucional no válida.';
  END IF;

  -- Verify motion exists and is currently open
  SELECT is_open, (options ? p_choice)
    INTO v_is_open, v_valid_option
    FROM public.motions
   WHERE id = p_motion_id;

  IF v_is_open IS NULL THEN
    RAISE EXCEPTION 'La moción seleccionada no existe.';
  END IF;

  IF NOT v_is_open THEN
    RAISE EXCEPTION 'La votación para esta moción ya está cerrada.';
  END IF;

  IF NOT COALESCE(v_valid_option, FALSE) THEN
    RAISE EXCEPTION 'Opción de voto no válida para esta moción.';
  END IF;

  -- 1. Record participation receipt (throws unique_violation if already voted)
  INSERT INTO public.vote_receipts (motion_id, user_id)
  VALUES (p_motion_id, v_user_id);

  -- 2. Record decoupled anonymous ballot
  INSERT INTO public.ballots (motion_id, choice)
  VALUES (p_motion_id, p_choice);

  RETURN jsonb_build_object(
    'status', 'ok',
    'message', 'Voto secreto registrado exitosamente.'
  );
EXCEPTION
  WHEN unique_violation THEN
    RAISE EXCEPTION 'Ya emitiste tu voto en esta moción.';
END;
$$;

GRANT EXECUTE ON FUNCTION public.cast_secret_vote(UUID, TEXT) TO authenticated;