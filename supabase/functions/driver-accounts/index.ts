// 진양 기사 계정 서버 (Supabase Edge Function: driver-accounts)
// 관리자 계정만 사용: 기사 등록(관리자가 대신 가입) — admin-accounts 와 따로 두어 하나가 멈춰도 다른 하나는 동작
// POST { action: 'create', name, phone, company_id, rank, password }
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
const RANKS = ['총괄', '이사', '팀장', '조장', '기사'];
const fmtPhone = (d: string) => d.length === 11 ? d.slice(0, 3) + '-' + d.slice(3, 7) + '-' + d.slice(7) : d.slice(0, 3) + '-' + d.slice(3, 6) + '-' + d.slice(6);

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  try {
    const token = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '');
    if (!token) return json({ error: '로그인이 필요해요' }, 401);
    const userDb = createClient(URL_, PUBLISHABLE || req.headers.get('apikey') || '', { global: { headers: { Authorization: 'Bearer ' + token } }, auth: { persistSession: false } });
    const who = await userDb.rpc('whoami');
    if (who.error || !who.data) return json({ error: '로그인이 필요해요' }, 401);
    const isAdm = await userDb.rpc('is_admin');
    if (!isAdm.data) return json({ error: '관리자 계정만 기사를 등록할 수 있어요' }, 403);

    const b = await req.json().catch(() => ({}));
    if (b.action !== 'create') return json({ error: '알 수 없는 요청이에요' }, 400);

    const name = String(b.name || '').trim();
    const digits = String(b.phone || '').replace(/[^0-9]/g, '');
    const cid = String(b.company_id || '');
    const rank = RANKS.includes(String(b.rank)) ? String(b.rank) : '기사';
    const pw = String(b.password || '');
    if (!name) return json({ error: '이름을 입력해 주세요' }, 400);
    if (!/^01[0-9]{8,9}$/.test(digits)) return json({ error: '휴대폰 번호를 정확히 입력해 주세요' }, 400);
    if (pw.length < 6) return json({ error: '처음 비밀번호는 6자리 이상으로 정해 주세요' }, 400);
    const { data: co } = await admin.from('companies').select('id').eq('id', cid).maybeSingle();
    if (!co) return json({ error: '소속 업체를 골라 주세요' }, 400);
    const phone = fmtPhone(digits);
    const { data: ap } = await admin.from('admin_phones').select('phone').eq('phone', phone).maybeSingle();
    if (ap) return json({ error: '관리자 번호로 등록된 번호라 기사로 등록할 수 없어요' }, 400);
    const { data: dup } = await admin.from('drivers').select('id,name,status').eq('phone', phone).maybeSingle();
    if (dup) return json({ error: '이미 등록된 번호예요 (' + dup.name + ' · ' + dup.status + ')' }, 409);

    const cu = await admin.auth.admin.createUser({
      email: digits + '@jinyang.app', password: pw, email_confirm: true,
      user_metadata: { name, phone, company_id: cid, sub_phone: '', address: '', must_change_pw: true, created_by_admin: String(who.data) },
    });
    if (cu.error || !cu.data.user) {
      const m = cu.error?.message || '';
      return json({ error: /registered|exists/i.test(m) ? '이미 가입된 휴대폰 번호예요' : '계정을 만들지 못했어요: ' + m }, /registered|exists/i.test(m) ? 409 : 500);
    }
    const uid = cu.data.user.id;
    // 가입 트리거(handle_new_user)가 drivers 에 넣은 줄을 바로 '활성'으로 (관리자가 등록했으니 승인 단계 없음)
    const up = await admin.from('drivers').update({ status: '활성', rank, company_id: cid, name, phone }).eq('id', uid).select('id').maybeSingle();
    if (up.error || !up.data) {
      const ins = await admin.from('drivers').insert({ id: uid, company_id: cid, name, phone, sub_phone: '', address: '', status: '활성', rank });
      if (ins.error) { await admin.auth.admin.deleteUser(uid); return json({ error: '기사 정보를 저장하지 못했어요: ' + ins.error.message }, 500); }
    }
    return json({ ok: true, driver_id: uid });
  } catch (e) {
    return json({ error: String((e as Error)?.message || e) }, 500);
  }
});
