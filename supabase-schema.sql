CREATE TABLE IF NOT EXISTS public.profiles (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  email TEXT UNIQUE NOT NULL,
  full_name TEXT DEFAULT '',
  phone TEXT DEFAULT '',
  customer_id TEXT UNIQUE NOT NULL,
  role TEXT NOT NULL DEFAULT 'user' CHECK (role IN ('user', 'admin')),
  is_premium BOOLEAN NOT NULL DEFAULT FALSE,
  premium_until TIMESTAMPTZ,
  pdf_count INTEGER NOT NULL DEFAULT 0,
  last_active TIMESTAMPTZ DEFAULT NOW(),
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.app_settings (
  key TEXT PRIMARY KEY,
  value JSONB NOT NULL DEFAULT '{}'::jsonb,
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.requests (
  id BIGSERIAL PRIMARY KEY,
  user_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  email TEXT NOT NULL,
  name TEXT DEFAULT '',
  phone TEXT DEFAULT '',
  request_type TEXT DEFAULT 'consultation',
  details TEXT DEFAULT '',
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'in_progress', 'completed', 'cancelled')),
  admin_notes TEXT DEFAULT '',
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.guidance_items (
  id BIGSERIAL PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  description TEXT DEFAULT '',
  category TEXT DEFAULT 'remedy',
  status TEXT DEFAULT 'active',
  daily_logs JSONB DEFAULT '[]'::jsonb,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.user_notes (
  id BIGSERIAL PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  title TEXT DEFAULT '',
  content TEXT DEFAULT '',
  chart_ref TEXT DEFAULT '',
  updated_at TIMESTAMPTZ DEFAULT NOW(),
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.payments (
  id BIGSERIAL PRIMARY KEY,
  user_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  email TEXT NOT NULL,
  amount NUMERIC(10,2) DEFAULT 0,
  plan_days INTEGER DEFAULT 30,
  utr_reference TEXT DEFAULT '',
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS BOOLEAN LANGUAGE sql SECURITY DEFINER STABLE AS $$
  SELECT EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid() AND role = 'admin');
$$;

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
  v_role TEXT := 'user';
  v_premium BOOLEAN := FALSE;
  v_cid TEXT;
BEGIN
  IF lower(NEW.email) = 'astrovastu.amar@gmail.com' THEN
    v_role := 'admin';
    v_premium := TRUE;
  END IF;
  v_cid := 'LA-' || upper(substr(md5(NEW.id::text), 1, 6));
  INSERT INTO public.profiles (id, email, full_name, customer_id, role, is_premium)
  VALUES (NEW.id, lower(NEW.email), COALESCE(NEW.raw_user_meta_data->>'full_name', ''), v_cid, v_role, v_premium)
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

CREATE OR REPLACE FUNCTION public.protect_profile_columns()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  IF NOT public.is_admin() THEN
    NEW.role := OLD.role;
    NEW.is_premium := OLD.is_premium;
    NEW.premium_until := OLD.premium_until;
    NEW.customer_id := OLD.customer_id;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_protect_profile_columns ON public.profiles;
CREATE TRIGGER trg_protect_profile_columns BEFORE UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.protect_profile_columns();

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.app_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.guidance_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_notes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users read own profile or admin reads all" ON public.profiles FOR SELECT USING (auth.uid() = id OR public.is_admin());
CREATE POLICY "Users update own profile or admin updates all" ON public.profiles FOR UPDATE USING (auth.uid() = id OR public.is_admin());
CREATE POLICY "Public read app settings" ON public.app_settings FOR SELECT USING (TRUE);
CREATE POLICY "Admin manage app settings" ON public.app_settings FOR ALL USING (public.is_admin()) WITH CHECK (public.is_admin());
CREATE POLICY "Users read own requests or admin reads all" ON public.requests FOR SELECT USING (auth.uid() = user_id OR public.is_admin());
CREATE POLICY "Anyone logged in can create request" ON public.requests FOR INSERT WITH CHECK (auth.uid() = user_id OR user_id IS NULL);
CREATE POLICY "Admin update requests" ON public.requests FOR UPDATE USING (public.is_admin());
CREATE POLICY "Admin delete requests" ON public.requests FOR DELETE USING (public.is_admin());
CREATE POLICY "Users read own guidance or admin all" ON public.guidance_items FOR SELECT USING (auth.uid() = user_id OR public.is_admin());
CREATE POLICY "Users update own guidance progress" ON public.guidance_items FOR UPDATE USING (auth.uid() = user_id OR public.is_admin());
CREATE POLICY "Admin insert guidance" ON public.guidance_items FOR INSERT WITH CHECK (public.is_admin());
CREATE POLICY "Admin remove guidance" ON public.guidance_items FOR DELETE USING (public.is_admin());
CREATE POLICY "Users manage own notes" ON public.user_notes FOR ALL USING (auth.uid() = user_id OR public.is_admin()) WITH CHECK (auth.uid() = user_id OR public.is_admin());
CREATE POLICY "Users read own payments or admin all" ON public.payments FOR SELECT USING (auth.uid() = user_id OR public.is_admin());
CREATE POLICY "Users submit payment proof" ON public.payments FOR INSERT WITH CHECK (auth.uid() = user_id);
CREATE POLICY "Admin manage payments" ON public.payments FOR UPDATE USING (public.is_admin());

INSERT INTO public.app_settings (key, value) VALUES
  ('access_rules', '{"vedic":"free","panchang":"free","lal_kitab":"premium","vastu_chakra":"premium","vastu_hit_theory":"premium","kp_astrology":"premium","astropulse":"admin"}'::jsonb),
  ('subscription_config', '{"payment_link":"","plan_price":"499","plan_days":30,"offer_text":"Special Offer: Unlock all Astro + Vastu tools","trial_coupon":"","whatsapp_number":""}'::jsonb),
  ('smart_config', '{"enabled":true,"banner_text":""}'::jsonb),
  ('homepage_config', '{"published":true}'::jsonb)
ON CONFLICT (key) DO NOTHING;
