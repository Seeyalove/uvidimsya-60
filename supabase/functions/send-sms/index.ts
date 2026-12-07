// Отправка СМС с кодом входа через российский сервис SMS.ru.
// Supabase вызывает эту функцию как «Send SMS Hook» (Authentication → Hooks).
// Нужны секреты функции:
//   SMSRU_API_ID          — ключ API из личного кабинета SMS.ru
//   SEND_SMS_HOOK_SECRET  — секрет, который Supabase показывает при создании хука (вида v1,whsec_...)
import { Webhook } from "https://esm.sh/standardwebhooks@1.0.0";

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  const hookSecret = Deno.env.get("SEND_SMS_HOOK_SECRET");
  const apiId = Deno.env.get("SMSRU_API_ID");
  if (!hookSecret || !apiId) {
    return json({ error: { http_code: 500, message: "SMS provider is not configured" } }, 500);
  }

  const payload = await req.text();
  let data: { user: { phone: string }; sms: { otp: string } };
  try {
    const wh = new Webhook(hookSecret.replace("v1,whsec_", ""));
    data = wh.verify(payload, Object.fromEntries(req.headers)) as typeof data;
  } catch (_) {
    return json({ error: { http_code: 401, message: "Invalid signature" } }, 401);
  }

  const phone = String(data.user?.phone ?? "").replace(/\D/g, "");
  const otp = String(data.sms?.otp ?? "");
  if (!phone || !/^\d{6}$/.test(otp)) {
    return json({ error: { http_code: 400, message: "Bad payload" } }, 400);
  }

  const params = new URLSearchParams({
    api_id: apiId,
    to: phone,
    msg: `Увидимся 60+: ваш код ${otp}. Никому его не сообщайте.`,
    json: "1",
  });
  try {
    const r = await fetch("https://sms.ru/sms/send", { method: "POST", body: params });
    const res = await r.json();
    const one = res?.sms?.[phone];
    if (res?.status !== "OK" || one?.status !== "OK") {
      console.error("sms.ru error", res?.status_text ?? one?.status_text);
      return json({ error: { http_code: 502, message: "SMS was not sent" } }, 502);
    }
  } catch (e) {
    console.error("sms.ru request failed", e);
    return json({ error: { http_code: 502, message: "SMS provider unavailable" } }, 502);
  }
  return json({});
});
