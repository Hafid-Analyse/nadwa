-- =====================================================================
--  تحديث: طابور المرافق — يرتّب المرافق الأسئلة التي يطرحها المنشّط
--  أسئلة الطابور تظهر أولًا عند المنشّط بترتيب المرافق، ثم البقية بالإعجابات
--  (الحاضرون والشاشة يبقون على ترتيب الإعجابات — الطابور لا يراه إلا المرافق والمنشّط)
--  Supabase ← SQL Editor ← New query ← الصق هذا الملف ← Run
--  آمن: لا يحذف أي بيانات، ويمكن تشغيله أكثر من مرة
-- =====================================================================

-- 1) مكان السؤال في الطابور (فارغ = ليس في الطابور)
alter table public.questions add column if not exists queue_pos int;

-- 2) السؤال يخرج من الطابور وحده عندما لا يعود "مقبولًا" (تمت الإجابة، أو أُخفي، أو أُرجع للمراجعة)
create or replace function public._queue_cleanup() returns trigger language plpgsql set search_path = public as $$
begin
  if new.status <> 'approved' then new.queue_pos := null; end if;
  return new;
end $$;
drop trigger if exists questions_queue_cleanup on public.questions;
create trigger questions_queue_cleanup before update of status on public.questions
  for each row execute function public._queue_cleanup();

-- 3) التحكم في الطابور — p_action: list | add | remove | up | down
--    يعيد دائمًا الطابور الحالي: قائمة معرّفات الأسئلة بالترتيب
create or replace function public.admin_queue(p_pin text, p_event uuid, p_question uuid default null, p_action text default 'list')
returns jsonb language plpgsql security definer set search_path = public as $$
declare q questions; nb questions;
begin
  if _check_pin(p_pin) is not null then return jsonb_build_object('error', _check_pin(p_pin)); end if;
  if p_action not in ('list','add','remove','up','down') then raise exception 'أمر غير صحيح' using errcode = 'P0001'; end if;

  if p_action <> 'list' then
    select * into q from questions where id = p_question and event_id = p_event;
    if q.id is null then raise exception 'السؤال غير موجود' using errcode = 'P0001'; end if;

    if p_action = 'add' then
      if q.status <> 'approved' then raise exception 'يُضاف إلى الطابور السؤال المقبول فقط' using errcode = 'P0001'; end if;
      if q.queue_pos is null then
        update questions set queue_pos = coalesce((select max(queue_pos) from questions where event_id = p_event), 0) + 1
        where id = q.id;
      end if;

    elsif p_action = 'remove' then
      update questions set queue_pos = null where id = q.id;

    elsif q.queue_pos is not null then   -- up / down: تبديل المكان مع الجار
      if p_action = 'up' then
        select * into nb from questions where event_id = p_event and status = 'approved' and queue_pos < q.queue_pos
          order by queue_pos desc limit 1;
      else
        select * into nb from questions where event_id = p_event and status = 'approved' and queue_pos > q.queue_pos
          order by queue_pos asc limit 1;
      end if;
      if nb.id is not null then
        update questions set queue_pos = case when id = q.id then nb.queue_pos else q.queue_pos end
        where id in (q.id, nb.id);
      end if;
    end if;
  end if;

  return coalesce((select jsonb_agg(id order by queue_pos) from questions
                   where event_id = p_event and status = 'approved' and queue_pos is not null), '[]');
end $$;

-- 4) الصلاحيات
revoke execute on function public._queue_cleanup() from public, anon, authenticated;
grant execute on function public.admin_queue(text, uuid, uuid, text) to anon, authenticated;
