-- =====================================================================
--  تحديث: من يتحكم في المراحل؟ — المنشّط وحده / المرافق وحده / كلاهما
--  Supabase ← SQL Editor ← New query ← الصق هذا الملف ← Run
--  آمن: لا يحذف أي بيانات، ويمكن تشغيله أكثر من مرة
--  (يتطلب أن يكون update-phases.sql قد شُغّل قبله)
-- =====================================================================

-- 1) خانة الإعداد لكل ندوة (الافتراضي: كلاهما)
alter table public.events add column if not exists phase_control text not null default 'both';
do $$ begin
  alter table public.events add constraint events_phase_control_chk check (phase_control in ('moderator','assistant','both'));
exception when duplicate_object then null; end $$;

-- 2) إضافة الإعداد إلى معلومات الندوة التي تقرؤها الصفحات
create or replace function public._event_json(e public.events)
returns jsonb language sql stable set search_path = public as $$
  select jsonb_build_object(
    'id', e.id, 'title', e.title, 'subtitle', e.subtitle, 'event_date', e.event_date,
    'speakers', to_jsonb(e.speakers), 'name_mode', e.name_mode, 'moderation', e.moderation,
    'is_open', e.is_open and _phase(e) = 'collect', 'max_len', e.max_len, 'accent', e.accent, 'logo_url', e.logo_url,
    'theme', e.theme, 'spotlight_id', e.spotlight_id, 'is_active', e.is_active,
    'phase', _phase(e), 'vote_ends_at', case when _phase(e) = 'vote' then e.vote_ends_at end, 'server_now', now(),
    'phase_control', e.phase_control)
$$;

-- 3) حفظ الإعداد من صفحة الإعدادات
create or replace function public.admin_set_phase_control(p_pin text, p_event uuid, p_mode text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare e events;
begin
  if _check_pin(p_pin) is not null then return jsonb_build_object('error', _check_pin(p_pin)); end if;
  if p_mode not in ('moderator','assistant','both') then raise exception 'خيار غير صحيح' using errcode = 'P0001'; end if;
  update events set phase_control = p_mode where id = p_event returning * into e;
  if e.id is null then raise exception 'الندوة غير موجودة' using errcode = 'P0001'; end if;
  return _event_json(e);
end $$;

-- 4) الصلاحيات
revoke execute on function public._event_json(public.events) from public, anon, authenticated;
grant execute on function public.admin_set_phase_control(text, uuid, text) to anon, authenticated;
