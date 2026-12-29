-- ============================================================================
-- BargeSlot v2 — Supabase Free Tier Schema & Row Level Security (RLS)
-- Tujuan: Menyembunyikan NOMOR WA OWNER, NAMA SUMBER, & RATE MODAL
--         sepenuhnya di sisi server (tidak bisa diintip lewat F12/View Source).
-- Estimasi biaya: Rp 0/bulan (Supabase Free Tier).
-- ============================================================================

-- 1. Tabel Admin (hanya user yang ada di tabel ini yang dianggap Admin)
create table if not exists public.admin_users (
  user_id uuid primary key references auth.users(id) on delete cascade,
  full_name text,
  created_at timestamptz default now()
);
alter table public.admin_users enable row level security;

create policy "admin_read_self" on public.admin_users
  for select using (auth.uid() = user_id);

-- Helper function cek apakah user saat ini adalah admin
create or replace function public.is_admin()
returns boolean language sql security definer stable as $$
  select exists (
    select 1 from public.admin_users where user_id = auth.uid()
  );
$$;

-- 2. Direktori Jetty / POL / POD (Publik boleh baca yg Active; Admin boleh semua)
create table if not exists public.jetties (
  id text primary key,
  name text not null,
  region text,
  province text,
  type text check (type in ('POL','Jetty','POD','Anchorage','PLTU/Smelter')),
  lat double precision,
  lng double precision,
  max_ft text,
  commodity text,
  notes text,
  status text default 'Pending' check (status in ('Active','Pending')),
  created_at timestamptz default now()
);
alter table public.jetties enable row level security;

create policy "jetties_public_read" on public.jetties
  for select using (status = 'Active' or public.is_admin());

create policy "jetties_admin_write" on public.jetties
  for all using (public.is_admin()) with check (public.is_admin());

-- 3. Listing Armada PUBLIK (TIDAK ADA kolom nomor owner/rate modal di tabel ini!)
create table if not exists public.units (
  id text primary key,
  vessel_type text not null default 'Tug & Barge',
  size_ft int default 0,
  cap text,
  contract text check (contract in ('FC','TC','FC/TC','SPOT')),
  zone text,
  pol_id text references public.jetties(id) on delete set null,
  pod_id text references public.jetties(id) on delete set null,
  pol text,
  pod text,
  is_open boolean default false,
  laycan date,
  public_rate text,
  terms text,
  status text default 'READY' check (status in ('READY','ON_INQUIRY','HOLD')),
  queue int default 0,
  last_verified timestamptz default now(),
  created_at timestamptz default now()
);
alter table public.units enable row level security;

create policy "units_public_read" on public.units
  for select using (true);

create policy "units_admin_write" on public.units
  for all using (public.is_admin()) with check (public.is_admin());

-- 4. VAULT PRIVAT ARMADA (Terkunci 100% — publik TIDAK BISA SELECT!)
create table if not exists public.unit_private_contacts (
  unit_id text primary key references public.units(id) on delete cascade,
  source_name text,
  source_phone text,
  source_role text,        -- Direct Owner | Direct Mandate | Co-Broker (1st Hand) | Co-Broker (Chain)
  source_channel text,     -- Grup WA | Facebook | Tranz | Database Pribadi
  owner_net_rate numeric,
  buyer_offer_rate numeric,
  my_fee_unit numeric,
  internal_notes text,
  raw_broadcast_text text,
  updated_at timestamptz default now()
);
alter table public.unit_private_contacts enable row level security;

create policy "unit_private_admin_only" on public.unit_private_contacts
  for all using (public.is_admin()) with check (public.is_admin());

-- 5. Cargo / Shipping Order PUBLIK
create table if not exists public.cargos (
  id text primary key,
  vessel_type text default 'Tug & Barge',
  commodity text not null,
  qty text,
  size_ft int default 0,
  contract text,
  zone text,
  pol_id text references public.jetties(id) on delete set null,
  pod_id text references public.jetties(id) on delete set null,
  pol text,
  pod text,
  laycan text,
  budget text,
  status text default 'Open' check (status in ('Open','Matched','Closed')),
  created_at timestamptz default now()
);
alter table public.cargos enable row level security;

create policy "cargos_public_read" on public.cargos
  for select using (true);

create policy "cargos_admin_write" on public.cargos
  for all using (public.is_admin()) with check (public.is_admin());

-- 6. VAULT PRIVAT CARGO / SO (Terkunci 100% — hanya Admin)
create table if not exists public.cargo_private_contacts (
  cargo_id text primary key references public.cargos(id) on delete cascade,
  source_name text,
  source_phone text,
  source_role text,
  source_channel text,
  internal_notes text,
  updated_at timestamptz default now()
);
alter table public.cargo_private_contacts enable row level security;

create policy "cargo_private_admin_only" on public.cargo_private_contacts
  for all using (public.is_admin()) with check (public.is_admin());

-- 7. Inbound Submission dari Pengunjung Publik (Titip Armada / Kirim SO)
-- Publik boleh INSERT (mengirim form), tapi TIDAK BISA membaca kiriman orang lain!
create table if not exists public.inbound_submissions (
  id bigserial primary key,
  kind text check (kind in ('OWNER_FLEET','CARGO_SO','INQUIRY')),
  payload jsonb not null,
  sender_name text,
  sender_phone text,
  status text default 'NEW' check (status in ('NEW','REVIEWED','PUBLISHED','REJECTED')),
  created_at timestamptz default now()
);
alter table public.inbound_submissions enable row level security;

create policy "inbound_public_insert" on public.inbound_submissions
  for insert with check (true);

create policy "inbound_admin_read_update" on public.inbound_submissions
  for select using (public.is_admin());

create policy "inbound_admin_update" on public.inbound_submissions
  for update using (public.is_admin());

-- 8. Cara menjadikan akun Anda sebagai Admin:
--    1) Buat user di Supabase Dashboard -> Authentication -> Users -> Add user
--    2) Salin UUID user tersebut, lalu jalankan:
--       insert into public.admin_users (user_id, full_name)
--       values ('PASTE-UUID-DI-SINI', 'Admin Utama BargeSlot');
