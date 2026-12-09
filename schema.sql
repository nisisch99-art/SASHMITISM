-- PHASE 2: run once in Supabase > SQL Editor
create table public.profiles (
  id uuid primary key references auth.users on delete cascade,
  email text, full_name text, avatar_url text, phone text,
  created_at timestamptz default now());
create table public.books (
  id uuid primary key default gen_random_uuid(),
  slug text unique not null, title text not null, subtitle text, description text,
  price_paise int not null check (price_paise >= 0),
  pages int, language text, published boolean not null default false,
  created_at timestamptz default now());
-- private file location, kept apart so it is never readable by the public
create table public.book_files (
  book_id uuid primary key references books on delete cascade, file_path text not null);
create table public.orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users, book_id uuid not null references books,
  amount_paise int not null,
  status text not null default 'created' check (status in ('created','paid','failed','expired')),
  gateway_order_id text unique, created_at timestamptz default now());
create table public.payments (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references orders, gateway_payment_id text unique,
  raw_event jsonb, verified_at timestamptz default now());
create table public.purchases (
  user_id uuid not null references auth.users, book_id uuid not null references books,
  order_id uuid references orders, granted_at timestamptz default now(),
  primary key (user_id, book_id));
create table public.reading_progress (
  user_id uuid not null references auth.users, book_id uuid not null references books,
  page int not null default 1, updated_at timestamptz default now(),
  primary key (user_id, book_id));
create table public.bookmarks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users, book_id uuid not null references books,
  page int not null, note text, created_at timestamptz default now());
create table public.admins (user_id uuid primary key references auth.users);

create function public.is_admin() returns boolean language sql security definer
set search_path = public stable as
$$ select exists (select 1 from admins where user_id = auth.uid()) $$;

create function public.handle_new_user() returns trigger language plpgsql security definer
set search_path = public as $$
begin
  insert into profiles (id, email, full_name, avatar_url)
  values (new.id, new.email,
    coalesce(new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name'),
    new.raw_user_meta_data->>'avatar_url')
  on conflict do nothing;
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
for each row execute function public.handle_new_user();

alter table profiles enable row level security;
alter table books enable row level security;
alter table book_files enable row level security;
alter table orders enable row level security;
alter table payments enable row level security;
alter table purchases enable row level security;
alter table reading_progress enable row level security;
alter table bookmarks enable row level security;
alter table admins enable row level security;

create policy "own profile read" on profiles for select using (id = auth.uid() or is_admin());
create policy "own profile update" on profiles for update using (id = auth.uid()) with check (id = auth.uid());
create policy "published books" on books for select using (published or is_admin());
create policy "admin manage books" on books for all using (is_admin()) with check (is_admin());
create policy "admin only files" on book_files for all using (is_admin()) with check (is_admin());
create policy "own orders" on orders for select using (user_id = auth.uid() or is_admin());
create policy "admin payments" on payments for select using (is_admin());
create policy "own purchases" on purchases for select using (user_id = auth.uid() or is_admin());
create policy "own progress" on reading_progress for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own bookmarks" on bookmarks for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own admin row" on admins for select using (user_id = auth.uid());
-- No client write policies exist on orders, payments, purchases:
-- only our server (webhook, service role) can create them.

insert into storage.buckets (id, name, public) values ('books', 'books', false) on conflict do nothing;
-- no storage policies = no direct client access to the book file

insert into books (slug, title, subtitle, description, price_paise, published)
values ('sashmitism', 'Sashmitism', 'Philosophical Meditations', 'Placeholder description', 15000, true);

-- LATER (after the client has signed in once with Google):
-- insert into admins select id from auth.users where email = 'sashmitprasad.author@gmail.com';
