"use strict";
// Dedicated notification-only worker. No fetch interception, caching or push subscription.
self.addEventListener("install",()=>self.skipWaiting());
self.addEventListener("notificationclick",event=>{
 event.notification.close();
 event.waitUntil((async()=>{
  const target=new URL("../console.html",self.location.href);
  const windows=await self.clients.matchAll({type:"window",includeUncontrolled:true});
  for(const client of windows){try{const u=new URL(client.url);if(u.origin===target.origin&&u.pathname===target.pathname){await client.focus();return;}}catch{}}
 })());
});
