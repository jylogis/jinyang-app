// 진양 관리자 계정 서버 (Supabase Edge Function: admin-accounts)
// 총관리자만 사용: 관리자 계정 만들기 / 비밀번호 초기화 / 삭제
import { createClient } from 'npm:@supabase/supabase-js@2';

function key(envList: string, legacy: string): string {
  try { const j = JSON.parse(Deno.env.get(envList) || '{}'); const v = j.default || Object.values(j)[0]; if (v) return String(v); } catch (_) { /* ignore */ }
  return Deno.env.get(legacy) || '';
}
const URL_ = Deno.env.get('SUPABASE_URL')!;
const SERVICE = key('SUPABASE_SECRET_KEYS', 'SUPABASE_SERVICE_ROLE_KEY');
const PUBLISHABLE = key('SUPABASE_PUBLISHABLE_KEYS', 'SUPABASE_ANON_KEY');
const admin = createClient(URL_, SERVICE, { auth: { persistSession: false, autoRefreshToken: false } });
const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...CORS, 'Content-Type': 'application/json' } });
const LOGIN_RE = /^[0-9A-Za-z가-힣._-]{2,20}$/;

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  try {
    const token = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '');
    if (!token) return json({ error: '로그인이 필요해요' }, 401);
    const userDb = createClient(URL_, PUBLISHABLE || req.headers.get('apikey') || '', { global: { headers: { Authorization: 'Bearer ' + token } }, auth: { persistSession: false } });
    const who = await userDb.rpc('whoami');
    if (who.error || !who.data) return json({ error: '로그인이 필요해요' }, 401);
    const me = String(who.data);
    const sup = await userDb.rpc('is_super');
    if (!sup.data) return json({ error: '총관리자만 할 수 있어요' }, 403);

    const b = await req.json().catch(() => ({}));

    if (b.action === 'create') {
      const loginId = String(b.login_id || '').trim(), name = String(b.name || '').trim(), pw = String(b.password || '');
      if (!LOGIN_RE.test(loginId)) return json({ error: '아이디는 한글·영문·숫자 2~20자로 정해 주세요' }, 400);
      if (/^[0-9-]+$/.test(loginId)) return json({ error: '숫자만으로 된 아이디는 기사 휴대폰 번호와 겹쳐서 쓸 수 없어요' }, 400);
      if (!name) return json({ error: '이름을 입력해 주세요' }, 400);
      if (pw.length < 6) return json({ error: '비밀번호는 6자리 이상으로 정해 주세요' }, 400);
      const { data: dup } = await admin.from('admin_accounts').select('user_id').ilike('login_id', loginId).maybeSingle();
      if (dup) return json({ error: '이미 있는 아이디예요' }, 409);
      const email = 'adm-' + crypto.randomUUID().replace(/-/g, '').slice(0, 12) + '@jinyang.app';
      const cu = await admin.auth.admin.createUser({ email, password: pw, email_confirm: true, user_metadata: { jy_admin: 'true', name } });
      if (cu.error || !cu.data.user) return json({ error: '계정을 만들지 못했어요: ' + (cu.error?.message || '') }, 500);
      const uid = cu.data.user.id;
      const a1 = await admin.from('admins').insert({ user_id: uid, name });
      const a2 = await admin.from('admin_accounts').insert({ user_id: uid, login_id: loginId, name, is_super: !!b.is_super, created_by: me });
      if (a1.error || a2.error) { await admin.auth.admin.deleteUser(uid); return json({ error: '등록하지 못했어요: ' + (a1.error?.message || a2.error?.message) }, 500); }
      return json({ ok: true, user_id: uid });
    }

    if (b.action === 'reset_password') {
      const pw = String(b.password || '');
      if (pw.length < 6) return json({ error: '비밀번호는 6자리 이상으로 정해 주세요' }, 400);
      const { data: t } = await admin.from('admin_accounts').select('user_id').eq('user_id', b.user_id).maybeSingle();
      if (!t) return json({ error: '관리자 계정을 찾을 수 없어요' }, 404);
      const r = await admin.auth.admin.updateUserById(String(b.user_id), { password: pw });
      if (r.error) return json({ error: '바꾸지 못했어요: ' + r.error.message }, 500);
      return json({ ok: true });
    }

    if (b.action === 'delete') {
      const uid = String(b.user_id || '');
      if (uid === me) return json({ error: '내 계정은 여기서 지울 수 없어요' }, 400);
      const { data: t } = await admin.from('admin_accounts').select('user_id,is_super,login_id').eq('user_id', uid).maybeSingle();
      if (!t) return json({ error: '관리자 계정을 찾을 수 없어요' }, 404);
      if (t.login_id === 'admin001') return json({ error: 'admin001 은 지울 수 없어요' }, 400);
      if (t.is_super) {
        const { count } = await admin.from('admin_accounts').select('user_id', { count: 'exact', head: true }).eq('is_super', true);
        if ((count || 0) <= 1) return json({ error: '마지막 총관리자는 지울 수 없어요' }, 400);
      }
      await admin.from('admin_accounts').delete().eq('user_id', uid);
      await admin.from('admins').delete().eq('user_id', uid);
      const r = await admin.auth.admin.deleteUser(uid);
      if (r.error) return json({ error: '지우지 못했어요: ' + r.error.message }, 500);
      return json({ ok: true });
    }

    return json({ error: '알 수 없는 요청이에요' }, 400);
  } catch (e) {
    return json({ error: String((e as Error)?.message || e) }, 500);
  }
});
