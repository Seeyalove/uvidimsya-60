// ТЕСТОВЫЙ вход без СМС: номер телефона + ПИН из 4 цифр.
// Функция только заводит учётную запись для номера (если её ещё нет), с паролем из ПИН.
// Вход потом делает само приложение обычным signInWithPassword.
// Перед настоящим запуском удалите эту функцию и выключите TEST_LOGIN в index.html.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "method" }, 405);
  let phone = "", pin = "";
  try {
    const b = await req.json();
    phone = String(b.phone ?? "");
    pin = String(b.pin ?? "");
  } catch (_) {
    return json({ error: "bad json" }, 400);
  }
  if (!/^7\d{10}$/.test(phone) || !/^\d{4}$/.test(pin)) return json({ error: "bad input" }, 400);

  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { error } = await admin.auth.admin.createUser({
    email: `${phone}@phone.uvidimsya.test`,
    password: `uvid60-${pin}`,
    email_confirm: true,
  });
  if (error && !/already|registered|exists/i.test(error.message)) {
    console.error(error);
    return json({ error: "create failed" }, 500);
  }
  return json({ ok: true, created: !error });
});
