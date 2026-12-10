-- Pixobricks database: the three migrations in order, in one file.
-- Paste into the Supabase SQL Editor and run once.

-- ===== 20260730115435_buildverse_schema.sql =====
-- BuildVerse Full Schema Migration
-- Covers: inventory_items, ai_builds, posts, creator_profiles, uploads, post_likes, post_bookmarks, follows

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. ENUM TYPES
-- ─────────────────────────────────────────────────────────────────────────────
DROP TYPE IF EXISTS public.brick_status CASCADE;
CREATE TYPE public.brick_status AS ENUM ('active', 'warning', 'inactive');

DROP TYPE IF EXISTS public.post_type CASCADE;
CREATE TYPE public.post_type AS ENUM ('project', 'image', 'video', 'instructions');

DROP TYPE IF EXISTS public.upload_type CASCADE;
CREATE TYPE public.upload_type AS ENUM ('image', 'video', 'document', 'model');

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. CORE TABLES
-- ─────────────────────────────────────────────────────────────────────────────

-- User profiles (intermediary for auth.users)
CREATE TABLE IF NOT EXISTS public.user_profiles (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    email TEXT NOT NULL UNIQUE,
    full_name TEXT NOT NULL DEFAULT '',
    username TEXT UNIQUE,
    avatar_url TEXT DEFAULT '',
    bio TEXT DEFAULT '',
    badge TEXT DEFAULT 'Builder',
    badge_color INTEGER DEFAULT 7028735,
    xp INTEGER DEFAULT 0,
    streak INTEGER DEFAULT 0,
    is_active BOOLEAN DEFAULT true,
    created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- Inventory items (brick scans)
CREATE TABLE IF NOT EXISTS public.inventory_items (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    category TEXT NOT NULL DEFAULT 'Bricks',
    piece_id TEXT NOT NULL DEFAULT '',
    count INTEGER NOT NULL DEFAULT 0,
    image_url TEXT DEFAULT '',
    semantic_label TEXT DEFAULT '',
    brick_status public.brick_status DEFAULT 'active'::public.brick_status,
    is_favorite BOOLEAN DEFAULT false,
    last_scanned TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- AI builds
CREATE TABLE IF NOT EXISTS public.ai_builds (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
    prompt TEXT NOT NULL,
    style TEXT NOT NULL DEFAULT 'Classic',
    title TEXT NOT NULL DEFAULT '',
    pieces INTEGER DEFAULT 0,
    difficulty TEXT DEFAULT 'Medium',
    build_time TEXT DEFAULT '',
    image_url TEXT DEFAULT '',
    match_percent INTEGER DEFAULT 0,
    accent_color INTEGER DEFAULT 7028735,
    is_saved BOOLEAN DEFAULT false,
    created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- Community posts
CREATE TABLE IF NOT EXISTS public.posts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
    post_type public.post_type NOT NULL DEFAULT 'project'::public.post_type,
    title TEXT NOT NULL,
    description TEXT DEFAULT '',
    image_url TEXT DEFAULT '',
    image_label TEXT DEFAULT '',
    tags TEXT[] DEFAULT ARRAY[]::TEXT[],
    likes_count INTEGER DEFAULT 0,
    comments_count INTEGER DEFAULT 0,
    bookmarks_count INTEGER DEFAULT 0,
    remixes_count INTEGER DEFAULT 0,
    created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- Post likes (junction)
CREATE TABLE IF NOT EXISTS public.post_likes (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    post_id UUID NOT NULL REFERENCES public.posts(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- Post bookmarks (junction)
CREATE TABLE IF NOT EXISTS public.post_bookmarks (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    post_id UUID NOT NULL REFERENCES public.posts(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- Follows (creator follow system)
CREATE TABLE IF NOT EXISTS public.follows (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    follower_id UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
    following_id UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- Uploads (media files metadata)
CREATE TABLE IF NOT EXISTS public.uploads (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
    post_id UUID REFERENCES public.posts(id) ON DELETE SET NULL,
    upload_type public.upload_type NOT NULL DEFAULT 'image'::public.upload_type,
    file_name TEXT NOT NULL,
    file_url TEXT NOT NULL,
    file_size INTEGER DEFAULT 0,
    mime_type TEXT DEFAULT '',
    created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. UNIQUE CONSTRAINTS (via partial indexes)
-- ─────────────────────────────────────────────────────────────────────────────
CREATE UNIQUE INDEX IF NOT EXISTS idx_post_likes_unique ON public.post_likes (post_id, user_id);
CREATE UNIQUE INDEX IF NOT EXISTS idx_post_bookmarks_unique ON public.post_bookmarks (post_id, user_id);
CREATE UNIQUE INDEX IF NOT EXISTS idx_follows_unique ON public.follows (follower_id, following_id);

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. INDEXES
-- ─────────────────────────────────────────────────────────────────────────────
CREATE INDEX IF NOT EXISTS idx_inventory_items_user_id ON public.inventory_items(user_id);
CREATE INDEX IF NOT EXISTS idx_inventory_items_category ON public.inventory_items(category);
CREATE INDEX IF NOT EXISTS idx_ai_builds_user_id ON public.ai_builds(user_id);
CREATE INDEX IF NOT EXISTS idx_posts_user_id ON public.posts(user_id);
CREATE INDEX IF NOT EXISTS idx_posts_created_at ON public.posts(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_posts_likes_count ON public.posts(likes_count DESC);
CREATE INDEX IF NOT EXISTS idx_post_likes_user_id ON public.post_likes(user_id);
CREATE INDEX IF NOT EXISTS idx_post_bookmarks_user_id ON public.post_bookmarks(user_id);
CREATE INDEX IF NOT EXISTS idx_follows_follower_id ON public.follows(follower_id);
CREATE INDEX IF NOT EXISTS idx_follows_following_id ON public.follows(following_id);
CREATE INDEX IF NOT EXISTS idx_uploads_user_id ON public.uploads(user_id);

-- ─────────────────────────────────────────────────────────────────────────────
-- 5. FUNCTIONS
-- ─────────────────────────────────────────────────────────────────────────────

-- Auto-create user profile on signup
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
    INSERT INTO public.user_profiles (id, email, full_name, avatar_url, username)
    VALUES (
        NEW.id,
        NEW.email,
        COALESCE(NEW.raw_user_meta_data->>'full_name', split_part(NEW.email, '@', 1)),
        COALESCE(NEW.raw_user_meta_data->>'avatar_url', ''),
        COALESCE(NEW.raw_user_meta_data->>'username', split_part(NEW.email, '@', 1))
    )
    ON CONFLICT (id) DO NOTHING;
    RETURN NEW;
END;
$$;

-- Update updated_at timestamp
CREATE OR REPLACE FUNCTION public.update_updated_at_column()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at = CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$;

-- Increment post likes count
CREATE OR REPLACE FUNCTION public.increment_likes(post_uuid UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
    UPDATE public.posts SET likes_count = likes_count + 1 WHERE id = post_uuid;
END;
$$;

-- Decrement post likes count
CREATE OR REPLACE FUNCTION public.decrement_likes(post_uuid UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
    UPDATE public.posts SET likes_count = GREATEST(0, likes_count - 1) WHERE id = post_uuid;
END;
$$;

-- Increment bookmarks count
CREATE OR REPLACE FUNCTION public.increment_bookmarks(post_uuid UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
    UPDATE public.posts SET bookmarks_count = bookmarks_count + 1 WHERE id = post_uuid;
END;
$$;

-- Decrement bookmarks count
CREATE OR REPLACE FUNCTION public.decrement_bookmarks(post_uuid UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
    UPDATE public.posts SET bookmarks_count = GREATEST(0, bookmarks_count - 1) WHERE id = post_uuid;
END;
$$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 6. ENABLE RLS
-- ─────────────────────────────────────────────────────────────────────────────
ALTER TABLE public.user_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inventory_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_builds ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.posts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.post_likes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.post_bookmarks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.follows ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.uploads ENABLE ROW LEVEL SECURITY;

-- ─────────────────────────────────────────────────────────────────────────────
-- 7. RLS POLICIES
-- ─────────────────────────────────────────────────────────────────────────────

-- user_profiles: own row management
DROP POLICY IF EXISTS "users_manage_own_user_profiles" ON public.user_profiles;
CREATE POLICY "users_manage_own_user_profiles"
ON public.user_profiles FOR ALL TO authenticated
USING (id = auth.uid()) WITH CHECK (id = auth.uid());

DROP POLICY IF EXISTS "public_read_user_profiles" ON public.user_profiles;
CREATE POLICY "public_read_user_profiles"
ON public.user_profiles FOR SELECT TO public
USING (true);

-- inventory_items: own items
DROP POLICY IF EXISTS "users_manage_own_inventory_items" ON public.inventory_items;
CREATE POLICY "users_manage_own_inventory_items"
ON public.inventory_items FOR ALL TO authenticated
USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());

-- ai_builds: own builds
DROP POLICY IF EXISTS "users_manage_own_ai_builds" ON public.ai_builds;
CREATE POLICY "users_manage_own_ai_builds"
ON public.ai_builds FOR ALL TO authenticated
USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());

-- posts: public read, own write
DROP POLICY IF EXISTS "public_read_posts" ON public.posts;
CREATE POLICY "public_read_posts"
ON public.posts FOR SELECT TO public
USING (true);

DROP POLICY IF EXISTS "users_manage_own_posts" ON public.posts;
CREATE POLICY "users_manage_own_posts"
ON public.posts FOR ALL TO authenticated
USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());

-- post_likes: own likes
DROP POLICY IF EXISTS "users_manage_own_post_likes" ON public.post_likes;
CREATE POLICY "users_manage_own_post_likes"
ON public.post_likes FOR ALL TO authenticated
USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS "public_read_post_likes" ON public.post_likes;
CREATE POLICY "public_read_post_likes"
ON public.post_likes FOR SELECT TO public
USING (true);

-- post_bookmarks: own bookmarks
DROP POLICY IF EXISTS "users_manage_own_post_bookmarks" ON public.post_bookmarks;
CREATE POLICY "users_manage_own_post_bookmarks"
ON public.post_bookmarks FOR ALL TO authenticated
USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());

-- follows: own follows
DROP POLICY IF EXISTS "users_manage_own_follows" ON public.follows;
CREATE POLICY "users_manage_own_follows"
ON public.follows FOR ALL TO authenticated
USING (follower_id = auth.uid()) WITH CHECK (follower_id = auth.uid());

DROP POLICY IF EXISTS "public_read_follows" ON public.follows;
CREATE POLICY "public_read_follows"
ON public.follows FOR SELECT TO public
USING (true);

-- uploads: own uploads
DROP POLICY IF EXISTS "users_manage_own_uploads" ON public.uploads;
CREATE POLICY "users_manage_own_uploads"
ON public.uploads FOR ALL TO authenticated
USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());

-- ─────────────────────────────────────────────────────────────────────────────
-- 8. TRIGGERS
-- ─────────────────────────────────────────────────────────────────────────────
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
    AFTER INSERT ON auth.users
    FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

DROP TRIGGER IF EXISTS update_user_profiles_updated_at ON public.user_profiles;
CREATE TRIGGER update_user_profiles_updated_at
    BEFORE UPDATE ON public.user_profiles
    FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS update_inventory_items_updated_at ON public.inventory_items;
CREATE TRIGGER update_inventory_items_updated_at
    BEFORE UPDATE ON public.inventory_items
    FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS update_posts_updated_at ON public.posts;
CREATE TRIGGER update_posts_updated_at
    BEFORE UPDATE ON public.posts
    FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

-- ─────────────────────────────────────────────────────────────────────────────
-- 9. SEED DATA
-- ─────────────────────────────────────────────────────────────────────────────
DO $$
DECLARE
    user1_uuid UUID := gen_random_uuid();
    user2_uuid UUID := gen_random_uuid();
    user3_uuid UUID := gen_random_uuid();
    post1_uuid UUID := gen_random_uuid();
    post2_uuid UUID := gen_random_uuid();
    post3_uuid UUID := gen_random_uuid();
BEGIN
    -- Create auth users (trigger creates user_profiles automatically)
    INSERT INTO auth.users (
        id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
        created_at, updated_at, raw_user_meta_data, raw_app_meta_data,
        is_sso_user, is_anonymous, confirmation_token, confirmation_sent_at,
        recovery_token, recovery_sent_at, email_change_token_new, email_change,
        email_change_sent_at, email_change_token_current, email_change_confirm_status,
        reauthentication_token, reauthentication_sent_at, phone, phone_change,
        phone_change_token, phone_change_sent_at
    ) VALUES
        (user1_uuid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
         'brickwizard@buildverse.app', crypt('password123', gen_salt('bf', 10)), now(), now(), now(),
         jsonb_build_object('full_name', 'BrickWizard', 'username', 'brickwizard', 'avatar_url', 'https://images.unsplash.com/photo-1531218532332-2ad238829d9a?w=200'),
         jsonb_build_object('provider', 'email', 'providers', ARRAY['email']::TEXT[]),
         false, false, '', null, '', null, '', '', null, '', 0, '', null, null, '', '', null),
        (user2_uuid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
         'neonbuilder@buildverse.app', crypt('password123', gen_salt('bf', 10)), now(), now(), now(),
         jsonb_build_object('full_name', 'NeonBuilder', 'username', 'neonbuilder', 'avatar_url', 'https://images.unsplash.com/photo-1670841063394-d6909f7529aa?w=200'),
         jsonb_build_object('provider', 'email', 'providers', ARRAY['email']::TEXT[]),
         false, false, '', null, '', null, '', '', null, '', 0, '', null, null, '', '', null),
        (user3_uuid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
         'treebuilder@buildverse.app', crypt('password123', gen_salt('bf', 10)), now(), now(), now(),
         jsonb_build_object('full_name', 'TreeBuilder', 'username', 'treebuilder', 'avatar_url', 'https://images.unsplash.com/photo-1628258946069-bffa042dff5e?w=200'),
         jsonb_build_object('provider', 'email', 'providers', ARRAY['email']::TEXT[]),
         false, false, '', null, '', null, '', '', null, '', 0, '', null, null, '', '', null)
    ON CONFLICT (id) DO NOTHING;

    -- Update user_profiles with badge info (trigger creates them, we update extra fields)
    UPDATE public.user_profiles SET badge = 'Master Builder', badge_color = 7028735, xp = 27800, streak = 21
    WHERE id = user1_uuid;
    UPDATE public.user_profiles SET badge = 'Rising Star', badge_color = 16739229, xp = 12400, streak = 8
    WHERE id = user2_uuid;
    UPDATE public.user_profiles SET badge = 'Instructor', badge_color = 54484, xp = 18900, streak = 15
    WHERE id = user3_uuid;

    -- Inventory items for user1
    INSERT INTO public.inventory_items (id, user_id, name, category, piece_id, count, image_url, semantic_label, brick_status, is_favorite, last_scanned)
    VALUES
        (gen_random_uuid(), user1_uuid, 'Classic 2x4 Red Brick', 'Bricks', '3001', 48,
         'https://img.rocket.new/generatedImages/rocket_gen_img_11337548c-1785411151420.png',
         'Classic red 2x4 brick, rectangular with 8 round studs on top',
         'active'::public.brick_status, true, now() - interval '2 days'),
        (gen_random_uuid(), user1_uuid, '1x2 Blue Plate', 'Plates', '3023', 124,
         'https://img.rocket.new/generatedImages/rocket_gen_img_18eb955fe-1775472546149.png',
         'Blue 1x2 flat plate, thin rectangular piece with 2 round studs',
         'active'::public.brick_status, false, now() - interval '1 day'),
        (gen_random_uuid(), user1_uuid, 'Mechanical Axle 8L', 'Mechanical', '3707', 12,
         'https://img.rocket.new/generatedImages/rocket_gen_img_1741d33d0-1785411152080.png',
         'Grey Mechanical axle, long cylindrical rod for mechanical builds',
         'active'::public.brick_status, false, now() - interval '5 days'),
        (gen_random_uuid(), user1_uuid, 'Yellow 2x2 Corner Brick', 'Bricks', '2357', 6,
         'https://img.rocket.new/generatedImages/rocket_gen_img_1cebde495-1785411151523.png',
         'Yellow L-shaped corner brick with studs on two perpendicular faces',
         'warning'::public.brick_status, true, now() - interval '10 days'),
        (gen_random_uuid(), user1_uuid, 'Classic Explorer Figure', 'Figures', 'MF-EXP-01', 2,
         'https://img.rocket.new/generatedImages/rocket_gen_img_196041d8f-1773589255786.png',
         'explorer figure wearing khaki hat and backpack, smiling face print',
         'active'::public.brick_status, true, now() - interval '3 days'),
        (gen_random_uuid(), user1_uuid, '2x4 Green Plate', 'Plates', '3020', 87,
         'https://img.rocket.new/generatedImages/rocket_gen_img_1e5edc5d9-1785411151084.png',
         'Green 2x4 flat plate, thin wide piece with 8 round studs on top',
         'active'::public.brick_status, false, now() - interval '1 day'),
        (gen_random_uuid(), user1_uuid, 'Transparent Blue 1x1 Round', 'Special', '4073', 3,
         'https://img.rocket.new/generatedImages/rocket_gen_img_179043869-1765722092169.png',
         'Transparent blue 1x1 round stud piece, small circular jewel-like brick',
         'warning'::public.brick_status, false, now() - interval '15 days'),
        (gen_random_uuid(), user1_uuid, 'White 1x4 Brick', 'Bricks', '3010', 62,
         'https://img.rocket.new/generatedImages/rocket_gen_img_1711edc97-1775472544236.png',
         'White 1x4 rectangular brick with 4 round studs on top surface',
         'active'::public.brick_status, false, now() - interval '2 days')
    ON CONFLICT (id) DO NOTHING;

    -- AI builds for user1
    INSERT INTO public.ai_builds (id, user_id, prompt, style, title, pieces, difficulty, build_time, image_url, match_percent, accent_color, is_saved)
    VALUES
        (gen_random_uuid(), user1_uuid, 'Medieval Castle', 'Classic', 'Medieval Castle', 847, 'Advanced', '4-6 hrs',
         'https://images.unsplash.com/photo-1558618666-fcd25c85cd64?w=400', 94, 7028735, true),
        (gen_random_uuid(), user1_uuid, 'Space Station', 'Mechanical', 'Space Station Alpha', 1240, 'Expert', '8-10 hrs',
         'https://images.pexels.com/photos/586063/pexels-photo-586063.jpeg?w=400', 88, 54484, false)
    ON CONFLICT (id) DO NOTHING;

    -- Community posts
    INSERT INTO public.posts (id, user_id, post_type, title, description, image_url, image_label, tags, likes_count, comments_count, bookmarks_count, remixes_count)
    VALUES
        (post1_uuid, user1_uuid, 'project'::public.post_type,
         'Star Cruiser — 7,541 pieces',
         'Took 3 months to complete. Used custom lighting kit from BrickGlow. Step-by-step instructions included!',
         'https://images.unsplash.com/photo-1611068475024-c96a5ccadf2d',
         'Detailed brick spaceship model with custom LED lighting on dark background',
         ARRAY['Space', 'Advanced', 'Lighting'],
         2847, 312, 891, 47),
        (post2_uuid, user2_uuid, 'image'::public.post_type,
         'Neon City Skyline — Micro Build',
         'Inspired by cyberpunk aesthetics. All standard bricks, no special pieces needed.',
         'https://img.rocket.new/generatedImages/rocket_gen_img_10549a544-1785411735807.png',
         'Colorful city skyline with neon-colored buildings and tiny street lights at night',
         ARRAY['Cityscape', 'Micro', 'Neon'],
         1203, 89, 445, 23),
        (post3_uuid, user3_uuid, 'instructions'::public.post_type,
         'Modular Treehouse — Build Guide',
         '47-step illustrated guide. Beginner friendly. Includes parts list and substitution suggestions.',
         'https://img.rocket.new/generatedImages/rocket_gen_img_1aabeda96-1769248824295.png',
         'treehouse model with green leaves, wooden brown trunk and small windows surrounded by nature',
         ARRAY['Tutorial', 'Beginner', 'Nature'],
         3421, 567, 1230, 112)
    ON CONFLICT (id) DO NOTHING;

    -- Follows
    INSERT INTO public.follows (follower_id, following_id)
    VALUES
        (user2_uuid, user1_uuid),
        (user3_uuid, user1_uuid),
        (user1_uuid, user3_uuid)
    ON CONFLICT DO NOTHING;

EXCEPTION
    WHEN OTHERS THEN
        RAISE NOTICE 'Seed data error: %', SQLERRM;
END $$;

-- ===== 20260730121039_buildverse_profile_extended.sql =====
-- BuildVerse Profile Extended Fields Migration
-- Adds: collections, achievements, projects_count, hours_built, pieces_scanned,
--       favourite_themes, experience_level, building_streak, weekly_stats

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. EXTEND user_profiles TABLE
-- ─────────────────────────────────────────────────────────────────────────────
ALTER TABLE public.user_profiles
ADD COLUMN IF NOT EXISTS bio TEXT DEFAULT '',
ADD COLUMN IF NOT EXISTS location TEXT DEFAULT '',
ADD COLUMN IF NOT EXISTS website TEXT DEFAULT '',
ADD COLUMN IF NOT EXISTS experience_level TEXT DEFAULT 'Beginner',
ADD COLUMN IF NOT EXISTS building_streak INTEGER DEFAULT 0,
ADD COLUMN IF NOT EXISTS longest_streak INTEGER DEFAULT 0,
ADD COLUMN IF NOT EXISTS hours_built NUMERIC(8,1) DEFAULT 0,
ADD COLUMN IF NOT EXISTS pieces_scanned INTEGER DEFAULT 0,
ADD COLUMN IF NOT EXISTS projects_count INTEGER DEFAULT 0,
ADD COLUMN IF NOT EXISTS collections_count INTEGER DEFAULT 0,
ADD COLUMN IF NOT EXISTS favourite_themes TEXT[] DEFAULT ARRAY[]::TEXT[],
ADD COLUMN IF NOT EXISTS following_count INTEGER DEFAULT 0,
ADD COLUMN IF NOT EXISTS followers_count INTEGER DEFAULT 0,
ADD COLUMN IF NOT EXISTS total_likes_received INTEGER DEFAULT 0,
ADD COLUMN IF NOT EXISTS weekly_hours NUMERIC(5,1) DEFAULT 0,
ADD COLUMN IF NOT EXISTS weekly_pieces INTEGER DEFAULT 0,
ADD COLUMN IF NOT EXISTS weekly_builds INTEGER DEFAULT 0,
ADD COLUMN IF NOT EXISTS last_active_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP;

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. COLLECTIONS TABLE
-- ─────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.collections (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    description TEXT DEFAULT '',
    cover_image_url TEXT DEFAULT '',
    cover_image_label TEXT DEFAULT '',
    theme TEXT DEFAULT '',
    piece_count INTEGER DEFAULT 0,
    is_public BOOLEAN DEFAULT true,
    created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. ACHIEVEMENTS TABLE
-- ─────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.achievements (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    description TEXT DEFAULT '',
    icon TEXT DEFAULT '🏆',
    icon_color INTEGER DEFAULT 7028735,
    earned_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    achievement_type TEXT DEFAULT 'milestone',
    xp_reward INTEGER DEFAULT 0
);

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. INDEXES
-- ─────────────────────────────────────────────────────────────────────────────
CREATE INDEX IF NOT EXISTS idx_collections_user_id ON public.collections(user_id);
CREATE INDEX IF NOT EXISTS idx_collections_is_public ON public.collections(is_public);
CREATE INDEX IF NOT EXISTS idx_achievements_user_id ON public.achievements(user_id);
CREATE INDEX IF NOT EXISTS idx_achievements_earned_at ON public.achievements(earned_at DESC);

-- ─────────────────────────────────────────────────────────────────────────────
-- 5. FUNCTIONS
-- ─────────────────────────────────────────────────────────────────────────────

-- Sync followers_count on follows insert/delete
CREATE OR REPLACE FUNCTION public.sync_follow_counts()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        UPDATE public.user_profiles SET followers_count = followers_count + 1 WHERE id = NEW.following_id;
        UPDATE public.user_profiles SET following_count = following_count + 1 WHERE id = NEW.follower_id;
    ELSIF TG_OP = 'DELETE' THEN
        UPDATE public.user_profiles SET followers_count = GREATEST(0, followers_count - 1) WHERE id = OLD.following_id;
        UPDATE public.user_profiles SET following_count = GREATEST(0, following_count - 1) WHERE id = OLD.follower_id;
    END IF;
    RETURN COALESCE(NEW, OLD);
END;
$$;

-- Sync collections_count on collections insert/delete
CREATE OR REPLACE FUNCTION public.sync_collections_count()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        UPDATE public.user_profiles SET collections_count = collections_count + 1 WHERE id = NEW.user_id;
    ELSIF TG_OP = 'DELETE' THEN
        UPDATE public.user_profiles SET collections_count = GREATEST(0, collections_count - 1) WHERE id = OLD.user_id;
    END IF;
    RETURN COALESCE(NEW, OLD);
END;
$$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 6. ENABLE RLS
-- ─────────────────────────────────────────────────────────────────────────────
ALTER TABLE public.collections ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.achievements ENABLE ROW LEVEL SECURITY;

-- ─────────────────────────────────────────────────────────────────────────────
-- 7. RLS POLICIES
-- ─────────────────────────────────────────────────────────────────────────────

-- collections: public read, own write
DROP POLICY IF EXISTS "public_read_collections" ON public.collections;
CREATE POLICY "public_read_collections"
ON public.collections FOR SELECT TO public
USING (is_public = true);

DROP POLICY IF EXISTS "users_manage_own_collections" ON public.collections;
CREATE POLICY "users_manage_own_collections"
ON public.collections FOR ALL TO authenticated
USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());

-- achievements: public read, own write
DROP POLICY IF EXISTS "public_read_achievements" ON public.achievements;
CREATE POLICY "public_read_achievements"
ON public.achievements FOR SELECT TO public
USING (true);

DROP POLICY IF EXISTS "users_manage_own_achievements" ON public.achievements;
CREATE POLICY "users_manage_own_achievements"
ON public.achievements FOR ALL TO authenticated
USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());

-- ─────────────────────────────────────────────────────────────────────────────
-- 8. TRIGGERS
-- ─────────────────────────────────────────────────────────────────────────────
DROP TRIGGER IF EXISTS sync_follow_counts_trigger ON public.follows;
CREATE TRIGGER sync_follow_counts_trigger
    AFTER INSERT OR DELETE ON public.follows
    FOR EACH ROW EXECUTE FUNCTION public.sync_follow_counts();

DROP TRIGGER IF EXISTS sync_collections_count_trigger ON public.collections;
CREATE TRIGGER sync_collections_count_trigger
    AFTER INSERT OR DELETE ON public.collections
    FOR EACH ROW EXECUTE FUNCTION public.sync_collections_count();

DROP TRIGGER IF EXISTS update_collections_updated_at ON public.collections;
CREATE TRIGGER update_collections_updated_at
    BEFORE UPDATE ON public.collections
    FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

-- ─────────────────────────────────────────────────────────────────────────────
-- 9. SEED EXTENDED PROFILE DATA
-- ─────────────────────────────────────────────────────────────────────────────
DO $$
DECLARE
    existing_user_id UUID;
    second_user_id UUID;
BEGIN
    IF EXISTS (
        SELECT 1 FROM information_schema.tables
        WHERE table_schema = 'public' AND table_name = 'user_profiles'
    ) THEN
        SELECT id INTO existing_user_id FROM public.user_profiles ORDER BY created_at LIMIT 1;
        SELECT id INTO second_user_id FROM public.user_profiles ORDER BY created_at OFFSET 1 LIMIT 1;

        IF existing_user_id IS NOT NULL THEN
            -- Update extended profile fields for first user
            UPDATE public.user_profiles SET
                bio = 'Master builder with 10+ years of brick-building experience. Specialising in mechanical and space sets.',
                location = 'Copenhagen, Denmark',
                experience_level = 'Master',
                building_streak = 21,
                longest_streak = 42,
                hours_built = 847.5,
                pieces_scanned = 12480,
                projects_count = 112,
                collections_count = 8,
                favourite_themes = ARRAY['Space', 'Mechanical', 'City', 'Architecture'],
                following_count = 34,
                followers_count = 1240,
                total_likes_received = 28470,
                weekly_hours = 12.5,
                weekly_pieces = 340,
                weekly_builds = 3,
                last_active_at = now()
            WHERE id = existing_user_id;

            -- Achievements for first user
            INSERT INTO public.achievements (user_id, title, description, icon, icon_color, achievement_type, xp_reward, earned_at)
            VALUES
                (existing_user_id, 'Master Builder', 'Completed 100+ projects', '🏆', 7028735, 'milestone', 500, now() - interval '30 days'),
                (existing_user_id, '42-Day Streak', 'Built every day for 42 days', '🔥', 16739229, 'streak', 420, now() - interval '10 days'),
                (existing_user_id, 'Piece Scanner', 'Scanned 10,000+ pieces', '🔍', 54484, 'collection', 300, now() - interval '60 days'),
                (existing_user_id, 'Top Creator', 'Reached top 10 leaderboard', '⭐', 16766720, 'social', 250, now() - interval '20 days'),
                (existing_user_id, 'Diamond Tier', 'Earned 25,000+ XP', '💎', 54484, 'xp', 1000, now() - interval '5 days'),
                (existing_user_id, 'Viral Post', 'Post reached 2,000+ likes', '🚀', 16733085, 'social', 200, now() - interval '15 days')
            ON CONFLICT (id) DO NOTHING;

            -- Collections for first user
            INSERT INTO public.collections (user_id, title, description, cover_image_url, cover_image_label, theme, piece_count, is_public)
            VALUES
                (existing_user_id, 'Space Fleet', 'My complete space collection from 2015-2024', 'https://images.unsplash.com/photo-1611068475024-c96a5ccadf2d?w=400', 'Star Cruiser model with detailed cockpit and landing gear', 'Space', 3240, true),
                (existing_user_id, 'Mechanical Machines', 'Complex Mechanical builds with working mechanisms', 'https://images.pexels.com/photos/3861969/pexels-photo-3861969.jpeg?w=400', 'Complex mechanical Mechanical vehicle with gears and motors visible', 'Mechanical', 1870, true),
                (existing_user_id, 'City Skyline', 'Modular city buildings and infrastructure', 'https://images.pixabay.com/photo/2016/11/29/05/45/astronomy-1867616_1280.jpg?w=400', 'city skyline with tall buildings and street layout from above', 'City', 2100, true)
            ON CONFLICT (id) DO NOTHING;
        END IF;

        IF second_user_id IS NOT NULL THEN
            UPDATE public.user_profiles SET
                bio = 'Rising star in the brick-building community. Love neon and cyberpunk aesthetics.',
                experience_level = 'Advanced',
                building_streak = 8,
                longest_streak = 15,
                hours_built = 234.0,
                pieces_scanned = 4200,
                projects_count = 47,
                collections_count = 3,
                favourite_themes = ARRAY['Fantasy', 'City', 'Creator'],
                following_count = 89,
                followers_count = 430,
                total_likes_received = 12030,
                weekly_hours = 6.0,
                weekly_pieces = 120,
                weekly_builds = 2
            WHERE id = second_user_id;

            INSERT INTO public.achievements (user_id, title, description, icon, icon_color, achievement_type, xp_reward, earned_at)
            VALUES
                (second_user_id, 'Rising Star', 'Gained 400+ followers', '⭐', 16766720, 'social', 150, now() - interval '7 days'),
                (second_user_id, 'Speed Builder', 'Completed a build in under 1 hour', '⚡', 16766720, 'milestone', 100, now() - interval '14 days')
            ON CONFLICT (id) DO NOTHING;
        END IF;
    END IF;
EXCEPTION
    WHEN OTHERS THEN
        RAISE NOTICE 'Seed data error: %', SQLERRM;
END $$;

-- ===== 20260730122248_buildverse_full_architecture.sql =====
-- ============================================================
-- BuildVerse Full Backend Architecture Migration
-- Timestamp: 20260730122248
-- Covers: Storage, Comments, Notifications, Remixes,
--         Collections, Build Sessions, Push Tokens,
--         Offline Sync Queue, Indexes, RLS, Realtime,
--         Backup helpers, Edge Function support
-- ============================================================

-- ────────────────────────────────────────────────────────────
-- 1. STORAGE BUCKETS (via SQL helper function)
-- ────────────────────────────────────────────────────────────
-- Create storage buckets for BuildVerse assets
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES
  ('avatars',    'avatars',    true,  5242880,   ARRAY['image/jpeg','image/png','image/webp','image/gif']),
  ('post-media', 'post-media', true,  52428800,  ARRAY['image/jpeg','image/png','image/webp','image/gif','video/mp4','video/webm']),
  ('build-models','build-models', false, 104857600, ARRAY['model/gltf+json','model/gltf-binary','application/octet-stream']),
  ('documents',  'documents',  false, 10485760,  ARRAY['application/pdf','text/plain','application/json'])
ON CONFLICT (id) DO NOTHING;

-- Storage RLS: avatars bucket (public read, owner write)
DROP POLICY IF EXISTS "avatars_public_read" ON storage.objects;
CREATE POLICY "avatars_public_read"
ON storage.objects FOR SELECT TO public
USING (bucket_id = 'avatars');

DROP POLICY IF EXISTS "avatars_owner_upload" ON storage.objects;
CREATE POLICY "avatars_owner_upload"
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (bucket_id = 'avatars' AND (storage.foldername(name))[1] = auth.uid()::text);

DROP POLICY IF EXISTS "avatars_owner_update" ON storage.objects;
CREATE POLICY "avatars_owner_update"
ON storage.objects FOR UPDATE TO authenticated
USING (bucket_id = 'avatars' AND (storage.foldername(name))[1] = auth.uid()::text);

DROP POLICY IF EXISTS "avatars_owner_delete" ON storage.objects;
CREATE POLICY "avatars_owner_delete"
ON storage.objects FOR DELETE TO authenticated
USING (bucket_id = 'avatars' AND (storage.foldername(name))[1] = auth.uid()::text);

-- Storage RLS: post-media bucket (public read, owner write)
DROP POLICY IF EXISTS "post_media_public_read" ON storage.objects;
CREATE POLICY "post_media_public_read"
ON storage.objects FOR SELECT TO public
USING (bucket_id = 'post-media');

DROP POLICY IF EXISTS "post_media_owner_upload" ON storage.objects;
CREATE POLICY "post_media_owner_upload"
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (bucket_id = 'post-media' AND (storage.foldername(name))[1] = auth.uid()::text);

DROP POLICY IF EXISTS "post_media_owner_delete" ON storage.objects;
CREATE POLICY "post_media_owner_delete"
ON storage.objects FOR DELETE TO authenticated
USING (bucket_id = 'post-media' AND (storage.foldername(name))[1] = auth.uid()::text);

-- Storage RLS: build-models bucket (private, owner only)
DROP POLICY IF EXISTS "build_models_owner_all" ON storage.objects;
CREATE POLICY "build_models_owner_all"
ON storage.objects FOR ALL TO authenticated
USING (bucket_id = 'build-models' AND (storage.foldername(name))[1] = auth.uid()::text)
WITH CHECK (bucket_id = 'build-models' AND (storage.foldername(name))[1] = auth.uid()::text);

-- Storage RLS: documents bucket (private, owner only)
DROP POLICY IF EXISTS "documents_owner_all" ON storage.objects;
CREATE POLICY "documents_owner_all"
ON storage.objects FOR ALL TO authenticated
USING (bucket_id = 'documents' AND (storage.foldername(name))[1] = auth.uid()::text)
WITH CHECK (bucket_id = 'documents' AND (storage.foldername(name))[1] = auth.uid()::text);

-- ────────────────────────────────────────────────────────────
-- 2. NEW TABLES
-- ────────────────────────────────────────────────────────────

-- 2a. Comments (threaded, supports parent_id for replies)
CREATE TABLE IF NOT EXISTS public.comments (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  post_id       UUID NOT NULL REFERENCES public.posts(id) ON DELETE CASCADE,
  user_id       UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  parent_id     UUID REFERENCES public.comments(id) ON DELETE CASCADE,
  content       TEXT NOT NULL,
  likes_count   INTEGER DEFAULT 0,
  is_edited     BOOLEAN DEFAULT false,
  created_at    TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
  updated_at    TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- 2b. Comment likes
CREATE TABLE IF NOT EXISTS public.comment_likes (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  comment_id UUID NOT NULL REFERENCES public.comments(id) ON DELETE CASCADE,
  user_id    UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- 2c. Notifications
DROP TYPE IF EXISTS public.notification_type CASCADE;
CREATE TYPE public.notification_type AS ENUM (
  'like', 'comment', 'follow', 'mention', 'remix',
  'achievement', 'system', 'build_complete'
);

CREATE TABLE IF NOT EXISTS public.notifications (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id       UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  actor_id      UUID REFERENCES public.user_profiles(id) ON DELETE SET NULL,
  type          public.notification_type NOT NULL,
  title         TEXT NOT NULL DEFAULT '',
  body          TEXT NOT NULL DEFAULT '',
  data          JSONB DEFAULT '{}'::jsonb,
  is_read       BOOLEAN DEFAULT false,
  created_at    TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- 2d. Push notification tokens
CREATE TABLE IF NOT EXISTS public.push_tokens (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id    UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  token      TEXT NOT NULL,
  platform   TEXT NOT NULL DEFAULT 'android',
  is_active  BOOLEAN DEFAULT true,
  created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- 2e. Post remixes (tracks which post was remixed from which)
CREATE TABLE IF NOT EXISTS public.post_remixes (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  original_id    UUID NOT NULL REFERENCES public.posts(id) ON DELETE CASCADE,
  remix_id       UUID NOT NULL REFERENCES public.posts(id) ON DELETE CASCADE,
  created_at     TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- 2f. Collection items (junction: collections ↔ posts)
CREATE TABLE IF NOT EXISTS public.collection_items (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  collection_id UUID NOT NULL REFERENCES public.collections(id) ON DELETE CASCADE,
  post_id       UUID NOT NULL REFERENCES public.posts(id) ON DELETE CASCADE,
  added_at      TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- 2g. Build sessions (tracks active building time for XP/stats)
CREATE TABLE IF NOT EXISTS public.build_sessions (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id      UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  ai_build_id  UUID REFERENCES public.ai_builds(id) ON DELETE SET NULL,
  started_at   TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
  ended_at     TIMESTAMPTZ,
  duration_min INTEGER DEFAULT 0,
  pieces_used  INTEGER DEFAULT 0,
  notes        TEXT DEFAULT ''
);

-- 2h. Offline sync queue (client-side mutations pending upload)
DROP TYPE IF EXISTS public.sync_operation CASCADE;
CREATE TYPE public.sync_operation AS ENUM ('insert', 'update', 'delete');

CREATE TABLE IF NOT EXISTS public.sync_queue (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id      UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  table_name   TEXT NOT NULL,
  operation    public.sync_operation NOT NULL,
  record_id    UUID,
  payload      JSONB NOT NULL DEFAULT '{}'::jsonb,
  is_processed BOOLEAN DEFAULT false,
  retry_count  INTEGER DEFAULT 0,
  error_msg    TEXT,
  created_at   TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
  processed_at TIMESTAMPTZ
);

-- 2i. App config / feature flags (server-driven config)
CREATE TABLE IF NOT EXISTS public.app_config (
  key        TEXT PRIMARY KEY,
  value      JSONB NOT NULL DEFAULT '{}'::jsonb,
  updated_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- ────────────────────────────────────────────────────────────
-- 3. POSTGRES INDEXES (performance-critical queries)
-- ────────────────────────────────────────────────────────────

-- user_profiles
CREATE INDEX IF NOT EXISTS idx_user_profiles_username       ON public.user_profiles(username);
CREATE INDEX IF NOT EXISTS idx_user_profiles_xp_desc        ON public.user_profiles(xp DESC);
CREATE INDEX IF NOT EXISTS idx_user_profiles_last_active    ON public.user_profiles(last_active_at DESC);
CREATE INDEX IF NOT EXISTS idx_user_profiles_experience     ON public.user_profiles(experience_level);

-- inventory_items
CREATE INDEX IF NOT EXISTS idx_inventory_user_id            ON public.inventory_items(user_id);
CREATE INDEX IF NOT EXISTS idx_inventory_category           ON public.inventory_items(category);
CREATE INDEX IF NOT EXISTS idx_inventory_is_favorite        ON public.inventory_items(user_id, is_favorite) WHERE is_favorite = true;
CREATE INDEX IF NOT EXISTS idx_inventory_piece_id           ON public.inventory_items(piece_id);

-- ai_builds
CREATE INDEX IF NOT EXISTS idx_ai_builds_user_id            ON public.ai_builds(user_id);
CREATE INDEX IF NOT EXISTS idx_ai_builds_created_at         ON public.ai_builds(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_ai_builds_is_saved           ON public.ai_builds(user_id, is_saved) WHERE is_saved = true;

-- posts
CREATE INDEX IF NOT EXISTS idx_posts_user_id                ON public.posts(user_id);
CREATE INDEX IF NOT EXISTS idx_posts_created_at             ON public.posts(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_posts_likes_count            ON public.posts(likes_count DESC);
CREATE INDEX IF NOT EXISTS idx_posts_post_type              ON public.posts(post_type);
CREATE INDEX IF NOT EXISTS idx_posts_tags_gin               ON public.posts USING GIN(tags);

-- post_likes / post_bookmarks
CREATE UNIQUE INDEX IF NOT EXISTS idx_post_likes_unique     ON public.post_likes(post_id, user_id);
CREATE INDEX IF NOT EXISTS idx_post_likes_user_id           ON public.post_likes(user_id);
CREATE UNIQUE INDEX IF NOT EXISTS idx_post_bookmarks_unique ON public.post_bookmarks(post_id, user_id);
CREATE INDEX IF NOT EXISTS idx_post_bookmarks_user_id       ON public.post_bookmarks(user_id);

-- follows
CREATE UNIQUE INDEX IF NOT EXISTS idx_follows_unique        ON public.follows(follower_id, following_id);
CREATE INDEX IF NOT EXISTS idx_follows_follower_id          ON public.follows(follower_id);
CREATE INDEX IF NOT EXISTS idx_follows_following_id         ON public.follows(following_id);

-- comments
CREATE INDEX IF NOT EXISTS idx_comments_post_id             ON public.comments(post_id);
CREATE INDEX IF NOT EXISTS idx_comments_user_id             ON public.comments(user_id);
CREATE INDEX IF NOT EXISTS idx_comments_parent_id           ON public.comments(parent_id);
CREATE INDEX IF NOT EXISTS idx_comments_created_at          ON public.comments(created_at DESC);

-- comment_likes
CREATE UNIQUE INDEX IF NOT EXISTS idx_comment_likes_unique  ON public.comment_likes(comment_id, user_id);

-- notifications
CREATE INDEX IF NOT EXISTS idx_notifications_user_id        ON public.notifications(user_id);
CREATE INDEX IF NOT EXISTS idx_notifications_unread         ON public.notifications(user_id, is_read) WHERE is_read = false;
CREATE INDEX IF NOT EXISTS idx_notifications_created_at     ON public.notifications(created_at DESC);

-- push_tokens
CREATE UNIQUE INDEX IF NOT EXISTS idx_push_tokens_unique    ON public.push_tokens(user_id, token);
CREATE INDEX IF NOT EXISTS idx_push_tokens_active           ON public.push_tokens(user_id) WHERE is_active = true;

-- collections
CREATE INDEX IF NOT EXISTS idx_collections_user_id          ON public.collections(user_id);
CREATE INDEX IF NOT EXISTS idx_collection_items_collection  ON public.collection_items(collection_id);
CREATE UNIQUE INDEX IF NOT EXISTS idx_collection_items_unique ON public.collection_items(collection_id, post_id);

-- build_sessions
CREATE INDEX IF NOT EXISTS idx_build_sessions_user_id       ON public.build_sessions(user_id);
CREATE INDEX IF NOT EXISTS idx_build_sessions_started_at    ON public.build_sessions(started_at DESC);

-- sync_queue
CREATE INDEX IF NOT EXISTS idx_sync_queue_user_pending      ON public.sync_queue(user_id, is_processed) WHERE is_processed = false;
CREATE INDEX IF NOT EXISTS idx_sync_queue_created_at        ON public.sync_queue(created_at ASC);

-- achievements
CREATE INDEX IF NOT EXISTS idx_achievements_user_id         ON public.achievements(user_id);
CREATE INDEX IF NOT EXISTS idx_achievements_type            ON public.achievements(achievement_type);

-- uploads
CREATE INDEX IF NOT EXISTS idx_uploads_user_id              ON public.uploads(user_id);
CREATE INDEX IF NOT EXISTS idx_uploads_post_id              ON public.uploads(post_id);

-- ────────────────────────────────────────────────────────────
-- 4. FUNCTIONS (must be before RLS policies that reference them)
-- ────────────────────────────────────────────────────────────

-- 4a. Update updated_at timestamp
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  NEW.updated_at = CURRENT_TIMESTAMP;
  RETURN NEW;
END;
$$;

-- 4b. Auto-increment comments_count on posts
CREATE OR REPLACE FUNCTION public.increment_comments_count()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER AS $$
BEGIN
  UPDATE public.posts SET comments_count = comments_count + 1 WHERE id = NEW.post_id;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.decrement_comments_count()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER AS $$
BEGIN
  UPDATE public.posts SET comments_count = GREATEST(0, comments_count - 1) WHERE id = OLD.post_id;
  RETURN OLD;
END;
$$;

-- 4c. Auto-increment remixes_count on posts
CREATE OR REPLACE FUNCTION public.increment_remixes_count()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER AS $$
BEGIN
  UPDATE public.posts SET remixes_count = remixes_count + 1 WHERE id = NEW.original_id;
  RETURN NEW;
END;
$$;

-- 4d. Update user stats when build session ends
CREATE OR REPLACE FUNCTION public.apply_build_session_stats()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER AS $$
BEGIN
  IF NEW.ended_at IS NOT NULL AND OLD.ended_at IS NULL THEN
    UPDATE public.user_profiles
    SET
      hours_built   = hours_built + (NEW.duration_min::numeric / 60),
      pieces_scanned = pieces_scanned + NEW.pieces_used,
      weekly_hours  = weekly_hours + (NEW.duration_min::numeric / 60),
      weekly_pieces = weekly_pieces + NEW.pieces_used,
      xp            = xp + GREATEST(1, NEW.duration_min / 5),
      last_active_at = CURRENT_TIMESTAMP,
      updated_at    = CURRENT_TIMESTAMP
    WHERE id = NEW.user_id;
  END IF;
  RETURN NEW;
END;
$$;

-- 4e. Create notification helper
CREATE OR REPLACE FUNCTION public.create_notification(
  p_user_id  UUID,
  p_actor_id UUID,
  p_type     public.notification_type,
  p_title    TEXT,
  p_body     TEXT,
  p_data     JSONB DEFAULT '{}'::jsonb
)
RETURNS UUID LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
  notif_id UUID;
BEGIN
  -- Don't notify yourself
  IF p_user_id = p_actor_id THEN
    RETURN NULL;
  END IF;
  INSERT INTO public.notifications (user_id, actor_id, type, title, body, data)
  VALUES (p_user_id, p_actor_id, p_type, p_title, p_body, p_data)
  RETURNING id INTO notif_id;
  RETURN notif_id;
END;
$$;

-- 4f. Auto-notify on new like
CREATE OR REPLACE FUNCTION public.notify_on_like()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
  post_owner_id UUID;
  liker_name    TEXT;
BEGIN
  SELECT user_id INTO post_owner_id FROM public.posts WHERE id = NEW.post_id LIMIT 1;
  SELECT COALESCE(username, full_name) INTO liker_name FROM public.user_profiles WHERE id = NEW.user_id LIMIT 1;
  PERFORM public.create_notification(
    post_owner_id, NEW.user_id, 'like'::public.notification_type,
    'New Like', liker_name || ' liked your build',
    jsonb_build_object('post_id', NEW.post_id)
  );
  RETURN NEW;
END;
$$;

-- 4g. Auto-notify on new comment
CREATE OR REPLACE FUNCTION public.notify_on_comment()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
  post_owner_id UUID;
  commenter_name TEXT;
BEGIN
  SELECT user_id INTO post_owner_id FROM public.posts WHERE id = NEW.post_id LIMIT 1;
  SELECT COALESCE(username, full_name) INTO commenter_name FROM public.user_profiles WHERE id = NEW.user_id LIMIT 1;
  PERFORM public.create_notification(
    post_owner_id, NEW.user_id, 'comment'::public.notification_type,
    'New Comment', commenter_name || ' commented on your build',
    jsonb_build_object('post_id', NEW.post_id, 'comment_id', NEW.id)
  );
  RETURN NEW;
END;
$$;

-- 4h. Auto-notify on new follow
CREATE OR REPLACE FUNCTION public.notify_on_follow()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
  follower_name TEXT;
BEGIN
  SELECT COALESCE(username, full_name) INTO follower_name FROM public.user_profiles WHERE id = NEW.follower_id LIMIT 1;
  PERFORM public.create_notification(
    NEW.following_id, NEW.follower_id, 'follow'::public.notification_type,
    'New Follower', follower_name || ' started following you',
    jsonb_build_object('follower_id', NEW.follower_id)
  );
  RETURN NEW;
END;
$$;

-- 4i. Process sync queue entry (called by Edge Function)
CREATE OR REPLACE FUNCTION public.process_sync_entry(p_entry_id UUID)
RETURNS BOOLEAN LANGUAGE plpgsql SECURITY DEFINER AS $$
BEGIN
  UPDATE public.sync_queue
  SET is_processed = true, processed_at = CURRENT_TIMESTAMP
  WHERE id = p_entry_id;
  RETURN FOUND;
END;
$$;

-- 4j. Get unread notification count
CREATE OR REPLACE FUNCTION public.get_unread_notification_count(p_user_id UUID)
RETURNS INTEGER LANGUAGE sql STABLE SECURITY DEFINER AS $$
  SELECT COUNT(*)::INTEGER FROM public.notifications
  WHERE user_id = p_user_id AND is_read = false;
$$;

-- 4k. Mark all notifications read
CREATE OR REPLACE FUNCTION public.mark_all_notifications_read(p_user_id UUID)
RETURNS VOID LANGUAGE sql SECURITY DEFINER AS $$
  UPDATE public.notifications SET is_read = true
  WHERE user_id = p_user_id AND is_read = false;
$$;

-- 4l. Weekly stats reset (called by scheduled Edge Function)
CREATE OR REPLACE FUNCTION public.reset_weekly_stats()
RETURNS VOID LANGUAGE sql SECURITY DEFINER AS $$
  UPDATE public.user_profiles
  SET weekly_hours = 0, weekly_pieces = 0, weekly_builds = 0;
$$;

-- 4m. Backup snapshot function (creates a JSONB snapshot of user data)
CREATE OR REPLACE FUNCTION public.get_user_backup_snapshot(p_user_id UUID)
RETURNS JSONB LANGUAGE plpgsql STABLE SECURITY DEFINER AS $$
DECLARE
  result JSONB;
BEGIN
  SELECT jsonb_build_object(
    'profile',      (SELECT row_to_json(p) FROM public.user_profiles p WHERE id = p_user_id),
    'inventory',    (SELECT jsonb_agg(row_to_json(i)) FROM public.inventory_items i WHERE user_id = p_user_id),
    'ai_builds',    (SELECT jsonb_agg(row_to_json(b)) FROM public.ai_builds b WHERE user_id = p_user_id),
    'collections',  (SELECT jsonb_agg(row_to_json(c)) FROM public.collections c WHERE user_id = p_user_id),
    'achievements', (SELECT jsonb_agg(row_to_json(a)) FROM public.achievements a WHERE user_id = p_user_id),
    'exported_at',  CURRENT_TIMESTAMP
  ) INTO result;
  RETURN result;
END;
$$;

-- 4n. is_valid_user helper (for non-user tables)
CREATE OR REPLACE FUNCTION public.is_valid_user()
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_profiles WHERE id = auth.uid() AND is_active = true
  );
$$;

-- ────────────────────────────────────────────────────────────
-- 5. ENABLE RLS ON NEW TABLES
-- ────────────────────────────────────────────────────────────

ALTER TABLE public.comments          ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.comment_likes     ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications     ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.push_tokens       ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.post_remixes      ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.collection_items  ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.build_sessions    ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sync_queue        ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.app_config        ENABLE ROW LEVEL SECURITY;

-- ────────────────────────────────────────────────────────────
-- 6. RLS POLICIES
-- ────────────────────────────────────────────────────────────

-- comments: public read, owner write
DROP POLICY IF EXISTS "comments_public_read" ON public.comments;
CREATE POLICY "comments_public_read"
ON public.comments FOR SELECT TO public USING (true);

DROP POLICY IF EXISTS "comments_owner_insert" ON public.comments;
CREATE POLICY "comments_owner_insert"
ON public.comments FOR INSERT TO authenticated
WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS "comments_owner_update" ON public.comments;
CREATE POLICY "comments_owner_update"
ON public.comments FOR UPDATE TO authenticated
USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS "comments_owner_delete" ON public.comments;
CREATE POLICY "comments_owner_delete"
ON public.comments FOR DELETE TO authenticated
USING (user_id = auth.uid());

-- comment_likes: public read, owner write
DROP POLICY IF EXISTS "comment_likes_public_read" ON public.comment_likes;
CREATE POLICY "comment_likes_public_read"
ON public.comment_likes FOR SELECT TO public USING (true);

DROP POLICY IF EXISTS "comment_likes_owner_manage" ON public.comment_likes;
CREATE POLICY "comment_likes_owner_manage"
ON public.comment_likes FOR ALL TO authenticated
USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());

-- notifications: private to owner
DROP POLICY IF EXISTS "notifications_owner_all" ON public.notifications;
CREATE POLICY "notifications_owner_all"
ON public.notifications FOR ALL TO authenticated
USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());

-- push_tokens: private to owner
DROP POLICY IF EXISTS "push_tokens_owner_all" ON public.push_tokens;
CREATE POLICY "push_tokens_owner_all"
ON public.push_tokens FOR ALL TO authenticated
USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());

-- post_remixes: public read, owner write
DROP POLICY IF EXISTS "post_remixes_public_read" ON public.post_remixes;
CREATE POLICY "post_remixes_public_read"
ON public.post_remixes FOR SELECT TO public USING (true);

DROP POLICY IF EXISTS "post_remixes_authenticated_insert" ON public.post_remixes;
CREATE POLICY "post_remixes_authenticated_insert"
ON public.post_remixes FOR INSERT TO authenticated
WITH CHECK (true);

-- collection_items: owner manages, public reads public collections
DROP POLICY IF EXISTS "collection_items_read" ON public.collection_items;
CREATE POLICY "collection_items_read"
ON public.collection_items FOR SELECT TO public
USING (
  EXISTS (
    SELECT 1 FROM public.collections c
    WHERE c.id = collection_id AND (c.is_public = true OR c.user_id = auth.uid())
  )
);

DROP POLICY IF EXISTS "collection_items_owner_write" ON public.collection_items;
CREATE POLICY "collection_items_owner_write"
ON public.collection_items FOR ALL TO authenticated
USING (
  EXISTS (SELECT 1 FROM public.collections c WHERE c.id = collection_id AND c.user_id = auth.uid())
)
WITH CHECK (
  EXISTS (SELECT 1 FROM public.collections c WHERE c.id = collection_id AND c.user_id = auth.uid())
);

-- build_sessions: private to owner
DROP POLICY IF EXISTS "build_sessions_owner_all" ON public.build_sessions;
CREATE POLICY "build_sessions_owner_all"
ON public.build_sessions FOR ALL TO authenticated
USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());

-- sync_queue: private to owner
DROP POLICY IF EXISTS "sync_queue_owner_all" ON public.sync_queue;
CREATE POLICY "sync_queue_owner_all"
ON public.sync_queue FOR ALL TO authenticated
USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());

-- app_config: public read, no write from client
DROP POLICY IF EXISTS "app_config_public_read" ON public.app_config;
CREATE POLICY "app_config_public_read"
ON public.app_config FOR SELECT TO public USING (true);

-- ────────────────────────────────────────────────────────────
-- 7. TRIGGERS
-- ────────────────────────────────────────────────────────────

-- updated_at triggers
DROP TRIGGER IF EXISTS set_updated_at_comments ON public.comments;
CREATE TRIGGER set_updated_at_comments
  BEFORE UPDATE ON public.comments
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

DROP TRIGGER IF EXISTS set_updated_at_push_tokens ON public.push_tokens;
CREATE TRIGGER set_updated_at_push_tokens
  BEFORE UPDATE ON public.push_tokens
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- comments count triggers
DROP TRIGGER IF EXISTS on_comment_insert ON public.comments;
CREATE TRIGGER on_comment_insert
  AFTER INSERT ON public.comments
  FOR EACH ROW EXECUTE FUNCTION public.increment_comments_count();

DROP TRIGGER IF EXISTS on_comment_delete ON public.comments;
CREATE TRIGGER on_comment_delete
  AFTER DELETE ON public.comments
  FOR EACH ROW EXECUTE FUNCTION public.decrement_comments_count();

-- remixes count trigger
DROP TRIGGER IF EXISTS on_remix_insert ON public.post_remixes;
CREATE TRIGGER on_remix_insert
  AFTER INSERT ON public.post_remixes
  FOR EACH ROW EXECUTE FUNCTION public.increment_remixes_count();

-- build session stats trigger
DROP TRIGGER IF EXISTS on_build_session_update ON public.build_sessions;
CREATE TRIGGER on_build_session_update
  AFTER UPDATE ON public.build_sessions
  FOR EACH ROW EXECUTE FUNCTION public.apply_build_session_stats();

-- notification triggers
DROP TRIGGER IF EXISTS on_post_like_notify ON public.post_likes;
CREATE TRIGGER on_post_like_notify
  AFTER INSERT ON public.post_likes
  FOR EACH ROW EXECUTE FUNCTION public.notify_on_like();

DROP TRIGGER IF EXISTS on_comment_notify ON public.comments;
CREATE TRIGGER on_comment_notify
  AFTER INSERT ON public.comments
  FOR EACH ROW EXECUTE FUNCTION public.notify_on_comment();

DROP TRIGGER IF EXISTS on_follow_notify ON public.follows;
CREATE TRIGGER on_follow_notify
  AFTER INSERT ON public.follows
  FOR EACH ROW EXECUTE FUNCTION public.notify_on_follow();

-- ────────────────────────────────────────────────────────────
-- 8. REALTIME PUBLICATION
-- ────────────────────────────────────────────────────────────

-- Enable realtime for key tables
ALTER PUBLICATION supabase_realtime ADD TABLE public.notifications;
ALTER PUBLICATION supabase_realtime ADD TABLE public.comments;
ALTER PUBLICATION supabase_realtime ADD TABLE public.posts;
ALTER PUBLICATION supabase_realtime ADD TABLE public.follows;

-- ────────────────────────────────────────────────────────────
-- 9. APP CONFIG SEED DATA
-- ────────────────────────────────────────────────────────────

INSERT INTO public.app_config (key, value) VALUES
  ('feature_flags', jsonb_build_object(
    'ar_enabled', true,
    'ai_builder_enabled', true,
    'community_enabled', true,
    'push_notifications_enabled', true,
    'offline_sync_enabled', true
  )),
  ('xp_rewards', jsonb_build_object(
    'post_created', 50,
    'post_liked', 5,
    'comment_posted', 10,
    'build_session_per_5min', 1,
    'achievement_earned', 100,
    'follower_gained', 20
  )),
  ('limits', jsonb_build_object(
    'max_inventory_items', 10000,
    'max_collections', 100,
    'max_ai_builds_saved', 500,
    'max_image_size_mb', 50,
    'max_video_size_mb', 100
  )),
  ('backup', jsonb_build_object(
    'auto_backup_enabled', true,
    'backup_frequency_days', 7,
    'retention_days', 90
  ))
ON CONFLICT (key) DO NOTHING;
