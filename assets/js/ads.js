(() => {
 document.addEventListener('DOMContentLoaded',async()=>{
  const slots=[...document.querySelectorAll('[data-ad-slot]')],c=window.DURANT_CONFIG||{};
  if(!slots.length||!window.supabase||!c.supabaseUrl||!c.supabaseAnonKey)return;
  const db=window.supabase.createClient(c.supabaseUrl,c.supabaseAnonKey);
  for(const el of slots){
   try{
    const {data,error}=await db.from('sponsor_campaigns').select('id,name,creative_url,click_url,alt_text,starts_at,ends_at,sponsors(name)').eq('placement',el.dataset.adSlot).eq('status','active').limit(20);
    if(error)continue;
    const now=Date.now(),campaign=(data||[]).find(x=>x.creative_url&&(!x.starts_at||new Date(x.starts_at).getTime()<=now)&&(!x.ends_at||new Date(x.ends_at).getTime()>=now));
    if(!campaign)continue;
    const link=document.createElement('a');link.href=campaign.click_url||'#';link.target='_blank';link.rel='sponsored noopener';
    const img=document.createElement('img');img.src=campaign.creative_url;img.alt=campaign.alt_text||campaign.name||'Sponsored message';img.loading='lazy';link.append(img);
    const label=document.createElement('div');label.className='sponsored-label';label.textContent=`Advertisement · Sponsored by ${campaign.sponsors?.name||'Partner'}`;
    el.replaceChildren(label,link);
    link.addEventListener('click',()=>{db.rpc('record_campaign_event',{campaign_id:campaign.id,event_type:'click'}).then(()=>{}).catch(()=>{});});
    if('IntersectionObserver'in window){const io=new IntersectionObserver(entries=>{if(entries.some(e=>e.isIntersecting)){db.rpc('record_campaign_event',{campaign_id:campaign.id,event_type:'impression'}).then(()=>{}).catch(()=>{});io.disconnect();}},{threshold:.5});io.observe(el);}
   }catch(_){/* advertising failure must never block editorial content */}
  }
 });
})();
