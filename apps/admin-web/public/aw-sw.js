// Notification-only worker: never caches authenticated pages or API responses.
self.addEventListener("push", event => {
  let data={};
  try { data=event.data?.json()||{}; } catch {}
  event.waitUntil(self.registration.showNotification("AW Distribution",{
    body:typeof data.tag==="string"&&/^aw-order-[a-f0-9-]{36}$/.test(data.tag)?"Nouvelle commande en ligne à traiter.":typeof data.tag==="string"&&/^aw-expense-[a-f0-9-]{36}$/.test(data.tag)?"Une échéance de dépense approche ou a expiré. Consultez Dépenses.":typeof data.tag==="string"&&/^aw-supplier-[a-f0-9-]{36}$/.test(data.tag)?"Une échéance fournisseur approche ou a expiré. Consultez Comptes fournisseurs.":"Une échéance véhicule approche ou a expiré. Consultez Mon véhicule.",
    tag:typeof data.tag==="string"&&/^aw-(vehicle|supplier|expense|order)-[a-f0-9-]{36}$/.test(data.tag)?data.tag:"aw-vehicle",
    icon:"/aw-icon.svg",
    data:{url:typeof data.tag==="string"&&/^aw-order-[a-f0-9-]{36}$/.test(data.tag)?"/connexion?awOrders=1":"/connexion"}
  }));
});
self.addEventListener("notificationclick", event=>{
  event.notification.close();
  event.waitUntil(clients.matchAll({type:"window",includeUncontrolled:true}).then(list=>{
    const client=list.find(c=>new URL(c.url).origin===self.location.origin&&new URL(c.url).pathname==="/connexion");
    const order=event.notification.data?.url==="/connexion?awOrders=1";
    if(client){if(order)client.postMessage({type:"AW_ORDER_ALERT"});return client.focus()}
    return clients.openWindow(order?"/connexion?awOrders=1":"/connexion");
  }));
});
