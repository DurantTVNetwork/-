import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
import webpush from "npm:web-push@3.6.7";
const cors={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"};
const json=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{...cors,"Content-Type":"application/json"}});
serve(async(req)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
 if(req.method!=="POST")return json({error:"Method not allowed"},405);
 const auth=req.headers.get("Authorization")||"";
 const url=Deno.env.get("SUPABASE_URL"),anon=Deno.env.get("SUPABASE_ANON_KEY"),service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
 const vapidPublic=Deno.env.get("VAPID_PUBLIC_KEY"),vapidPrivate=Deno.env.get("VAPID_PRIVATE_KEY"),vapidSubject=Deno.env.get("VAPID_SUBJECT");
 if(!url||!anon||!service||!vapidPublic||!vapidPrivate||!vapidSubject)return json({error:"Push service secrets are not configured"},503);
 const userClient=createClient(url,anon,{global:{headers:{Authorization:auth}}});
 const {data:{user},error:userError}=await userClient.auth.getUser();
 if(userError||!user)return json({error:"Unauthorized"},401);
 const adminClient=createClient(url,service);
 const {data:profile}=await adminClient.from("profiles").select("role").eq("id",user.id).single();
 if(!profile||!["admin","super_admin","managing_editor"].includes(profile.role))return json({error:"Forbidden"},403);
 let payload:any;try{payload=await req.json()}catch{return json({error:"Invalid JSON"},400)}
 const title=String(payload?.title||"").slice(0,120),body=String(payload?.body||"").slice(0,500),targetUrl=String(payload?.url||"notifications.html").slice(0,1000);
 if(!title||!body)return json({error:"Title and body are required"},400);
 webpush.setVapidDetails(vapidSubject,vapidPublic,vapidPrivate);
 const {data:subs,error}=await adminClient.from("push_subscriptions").select("id,subscription");
 if(error)return json({error:error.message},500);
 const settled=await Promise.allSettled((subs||[]).map((s:any)=>webpush.sendNotification(s.subscription,JSON.stringify({title,body,url:targetUrl}))));
 const stale=(subs||[]).filter((_s:any,i:number)=>{const r=settled[i];return r.status==="rejected"&&[404,410].includes(Number((r as any).reason?.statusCode));}).map((s:any)=>s.id);
 if(stale.length)await adminClient.from("push_subscriptions").delete().in("id",stale);
 return json({sent:settled.filter(r=>r.status==="fulfilled").length,failed:settled.filter(r=>r.status==="rejected").length,staleRemoved:stale.length});
});
