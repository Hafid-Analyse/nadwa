-- =====================================================================
--  تحديث: مراحل الندوة — 📝 جمع الأسئلة ← 👍 التصويت (بعدّاد) ← 🎤 الإجابة
--  Supabase ← SQL Editor ← New query ← الصق هذا الملف ← Run
--  آمن: لا يحذف أي بيانات، ويمكن تشغيله أكثر من مرة
-- =====================================================================

-- 1) أعمدة المرحلة ونهاية العدّاد
alter table public.events add column if not exists phase text not null default 'collect';
alter table public.events add column if not exists vote_ends_at timestamptz;
do $$ begin
  alter table public.events add constraint events_phase_chk check (phase in ('collect','vote','answer'));
exception when duplicate_object then null; end $$;

-- 2) المرحلة الفعلية: التصويت ينتهي وحده عند الصفر فيصير "إجابة"
create or replace function public._phase(e public.events)
returns text language sql stable set search_path = public as $$
  select case when e.phase = 'vote' and e.vote_ends_at is not null and e.vote_ends_at <= now() then 'answer' else e.phase end
$$;

create or replace function public._event_json(e public.events)
returns jsonb language sql stable set search_path = public as $$
  select jsonb_build_object(
    'id', e.id, 'title', e.title, 'subtitle', e.subtitle, 'event_date', e.event_date,
    'speakers', to_jsonb(e.speakers), 'name_mode', e.name_mode, 'moderation', e.moderation,
    'is_open', e.is_open and _phase(e) = 'collect', 'max_len', e.max_len, 'accent', e.accent, 'logo_url', e.logo_url,
    'theme', e.theme, 'spotlight_id', e.spotlight_id, 'is_active', e.is_active,
    'phase', _phase(e), 'vote_ends_at', case when _phase(e) = 'vote' then e.vote_ends_at end, 'server_now', now())
$$;

-- 3) لوحة الحاضر حسب المرحلة
--    جمع: أسئلته فقط (مع حالتها) وعدد الأسئلة المستلمة — لا أسئلة الآخرين
--    تصويت: القائمة كاملة مرتبة بالإعجابات
--    إجابة: السؤال المعروض الآن فقط + أسئلته
drop function if exists public.get_board(uuid, text, int);
create or replace function public.get_board(p_event uuid default null, p_order text default 'top', p_limit int default 60, p_device text default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare e events; ph text; qs jsonb := '[]'; ans jsonb := '[]'; spot jsonb; mine jsonb := '[]';
begin
  if p_event is null then select * into e from events where is_active limit 1;
  else select * into e from events where id = p_event; end if;
  if e.id is null then return jsonb_build_object('event', null); end if;
  ph := _phase(e);

  if ph = 'vote' then
    select coalesce(jsonb_agg(x), '[]') into qs from (
      select q.id, q.body b, q.author a, q.target t, q.likes l from questions q
      where q.event_id = e.id and q.status = 'approved'
      order by case when p_order = 'new' then null else q.likes end desc nulls last, q.created_at desc
      limit least(greatest(p_limit, 1), 200)) x;
    select coalesce(jsonb_agg(x), '[]') into ans from (
      select q.id, q.body b, q.author a, q.target t, q.likes l from questions q
      where q.event_id = e.id and q.status = 'answered' order by q.answered_at desc limit 30) x;
  end if;

  if ph <> 'collect' then
    select jsonb_build_object('id', q.id, 'b', q.body, 'a', q.author, 't', q.target, 'l', q.likes) into spot
      from questions q where q.id = e.spotlight_id and q.status in ('approved','answered');
  end if;

  if coalesce(length(p_device), 0) >= 8 then
    select coalesce(jsonb_agg(x order by x.c desc), '[]') into mine from (
      select q.id, q.body b, q.status s, q.likes l, q.created_at c from questions q
      where q.event_id = e.id and q.device_id = p_device and q.status <> 'hidden' limit 20) x;
  end if;

  return jsonb_build_object('event', _event_json(e), 'questions', qs, 'answered', ans, 'spotlight', spot, 'mine', mine,
    'received', (select count(*) from questions where event_id = e.id and status <> 'hidden'),
    'total', (select count(*) from questions where event_id = e.id and status in ('approved','answered')),
    'likes_total', (select coalesce(sum(likes), 0) from questions where event_id = e.id and status in ('approved','answered')));
end $$;

-- 4) إرسال سؤال: فقط في مرحلة الجمع والباب مفتوح
create or replace function public.submit_question(p_event uuid, p_body text, p_name text, p_target text, p_device text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare e events; v_body text; v_name text; v_status text; v_id uuid;
begin
  select * into e from events where id = p_event;
  if e.id is null then raise exception 'الندوة غير موجودة' using errcode = 'P0001'; end if;
  if _phase(e) <> 'collect' or not e.is_open then raise exception 'باب الأسئلة مغلق حاليًا' using errcode = 'P0001'; end if;
  if coalesce(length(p_device),0) < 8 then raise exception 'جهاز غير معروف' using errcode = 'P0001'; end if;
  v_body := btrim(regexp_replace(coalesce(p_body,''), '\s+', ' ', 'g'));
  if length(v_body) < 5 then raise exception 'السؤال قصير جدًا' using errcode = 'P0001'; end if;
  if length(v_body) > e.max_len then raise exception 'السؤال أطول من % حرفًا', e.max_len using errcode = 'P0001'; end if;
  v_name := left(btrim(coalesce(p_name,'')), 60);
  if e.name_mode = 'anonymous' then v_name := ''; end if;
  if e.name_mode = 'required' and length(v_name) < 2 then raise exception 'الرجاء كتابة اسمك' using errcode = 'P0001'; end if;
  if (select count(*) from questions where device_id = p_device and created_at > now() - interval '1 minute') >= 3 then
    raise exception 'أرسلت أسئلة كثيرة، انتظر دقيقة' using errcode = 'P0001';
  end if;
  if exists (select 1 from questions where event_id = e.id and device_id = p_device and body = v_body) then
    raise exception 'أرسلت هذا السؤال من قبل' using errcode = 'P0001';
  end if;
  v_status := case when e.moderation then 'pending' else 'approved' end;
  insert into questions (event_id, body, author, target, status, device_id)
  values (e.id, v_body, v_name, case when coalesce(p_target,'') = any(e.speakers) then p_target else '' end, v_status, p_device)
  returning id into v_id;
  return jsonb_build_object('status', v_status, 'id', v_id);
end $$;

-- 5) الإعجاب: فقط في مرحلة التصويت
create or replace function public.like_question(p_question uuid, p_device text, p_like boolean default true)
returns jsonb language plpgsql security definer set search_path = public as $$
declare n int; st text; e events;
begin
  if coalesce(length(p_device),0) < 8 then raise exception 'جهاز غير معروف' using errcode = 'P0001'; end if;
  select q.status into st from questions q where q.id = p_question;
  select ev.* into e from events ev join questions q on q.event_id = ev.id where q.id = p_question;
  if st is null or st not in ('approved','answered') then raise exception 'السؤال غير متاح' using errcode = 'P0001'; end if;
  if _phase(e) <> 'vote' then raise exception 'التصويت مغلق حاليًا' using errcode = 'P0001'; end if;
  if p_like then
    insert into likes (question_id, device_id) values (p_question, p_device) on conflict do nothing;
    get diagnostics n = row_count;
    if n > 0 then update questions set likes = likes + 1 where id = p_question; end if;
  else
    delete from likes where question_id = p_question and device_id = p_device;
    get diagnostics n = row_count;
    if n > 0 then update questions set likes = greatest(likes - 1, 0) where id = p_question; end if;
  end if;
  return jsonb_build_object('likes', (select likes from questions where id = p_question));
end $$;

-- 6) تغيير المرحلة (المنشّط والمرافق)
--    collect: يفتح باب الأسئلة | vote: يبدأ عدّادًا بـ p_minutes دقيقة (افتراضيًا 5) | answer: يغلق كل شيء
create or replace function public.admin_set_phase(p_pin text, p_event uuid, p_phase text, p_minutes numeric default 5)
returns jsonb language plpgsql security definer set search_path = public as $$
declare e events; m numeric;
begin
  if _check_pin(p_pin) is not null then return jsonb_build_object('error', _check_pin(p_pin)); end if;
  if p_phase not in ('collect','vote','answer') then raise exception 'مرحلة غير صحيحة' using errcode = 'P0001'; end if;
  m := least(greatest(coalesce(p_minutes, 5), 0.5), 120);
  update events set
    phase = p_phase,
    is_open = (p_phase = 'collect'),
    vote_ends_at = case when p_phase = 'vote' then now() + make_interval(secs => (m * 60)::int) else null end
  where id = p_event returning * into e;
  if e.id is null then raise exception 'الندوة غير موجودة' using errcode = 'P0001'; end if;
  return _event_json(e);
end $$;

-- إضافة وقت للتصويت (يعيد فتحه إن كان العدّاد قد انتهى)
create or replace function public.admin_add_vote_time(p_pin text, p_event uuid, p_minutes numeric default 1)
returns jsonb language plpgsql security definer set search_path = public as $$
declare e events; m numeric;
begin
  if _check_pin(p_pin) is not null then return jsonb_build_object('error', _check_pin(p_pin)); end if;
  m := least(greatest(coalesce(p_minutes, 1), 0.5), 60);
  update events set
    phase = 'vote', is_open = false,
    vote_ends_at = greatest(coalesce(vote_ends_at, now()), now()) + make_interval(secs => (m * 60)::int)
  where id = p_event returning * into e;
  if e.id is null then raise exception 'الندوة غير موجودة' using errcode = 'P0001'; end if;
  return _event_json(e);
end $$;

-- 7) الصلاحيات
revoke execute on function public._phase(public.events) from public, anon, authenticated;
revoke execute on function public._event_json(public.events) from public, anon, authenticated;
grant execute on function
  public.get_board(uuid, text, int, text),
  public.submit_question(uuid, text, text, text, text),
  public.like_question(uuid, text, boolean),
  public.admin_set_phase(text, uuid, text, numeric),
  public.admin_add_vote_time(text, uuid, numeric)
to anon, authenticated;
