// =====================================================================
//  إعدادات الاتصال بـ Supabase — غيّر السطرين فقط
//  تجدهما في: Supabase ← Project Settings ← API (أو API Keys)
// =====================================================================
window.NADWA_CONFIG = {
  SUPABASE_URL: 'https://plrazbpyvyucniaxleho.supabase.co',   // Project URL
  SUPABASE_KEY: 'sb_publishable_JR4WsQS6jpjzDf6wSm9UlQ_T55KlcWB',    // Publishable key (أو anon public)

  // كل كم ثانية تتحدث القوائم
  REFRESH_ATTENDEE_SEC: 30,   // هاتف الحاضر (مرحلتا الجمع والإجابة)
  REFRESH_ATTENDEE_VOTE_SEC: 5,  // هاتف الحاضر أثناء التصويت (ليظهر الترتيب والعدّاد حيًّا)
  VOTE_DEFAULT_MIN: 5,        // مدة التصويت الافتراضية بالدقائق
  REFRESH_SCREEN_SEC: 3,      // شاشة العرض
  REFRESH_MODERATOR_SEC: 3,   // لوحة المنشّط

  // الشعار الافتراضي (يمكن استبداله لندوة معيّنة من صفحة الإعدادات)
  DEFAULT_LOGO: 'assets/istiqama-logo.svg',              // للوضع الليلي
  DEFAULT_LOGO_LIGHT: 'assets/istiqama-logo-light.svg',  // للوضع النهاري

  // يتوقف التحديث التلقائي عند الحاضر بعد هذه المدة دون أي لمسة (لتوفير الاستهلاك)
  ATTENDEE_IDLE_MIN: 5,
};
