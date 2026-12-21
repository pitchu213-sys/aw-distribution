import {useMemo,useState} from "react";
import {Alert,Pressable,ScrollView,StatusBar as NativeStatusBar,StyleSheet,Text,TextInput,View} from "react-native";
import {StatusBar} from "expo-status-bar";
import {customers,products,trucks,formatMoney,packSaleLine,palette,label,type Language} from "@aw/shared";

type Screen="home"|"sale"|"stock"|"clients"|"load"|"collection"|"return"|"expenses"|"close"|"transfer";
const menu:{screen:Screen;fr:string;ar:string;symbol:string;primary?:boolean}[]=[
 {screen:"sale",fr:"Nouvelle vente",ar:"بيع جديد",symbol:"+",primary:true},
 {screen:"collection",fr:"Recouvrement",ar:"استخلاص",symbol:"↙",primary:true},
 {screen:"stock",fr:"Mon stock",ar:"مخزوني",symbol:"▤"},
 {screen:"load",fr:"Chargement",ar:"تحميل",symbol:"↑"},
 {screen:"clients",fr:"Clients",ar:"الحرفاء",symbol:"◎"},
 {screen:"return",fr:"Retour dépôt",ar:"إرجاع للمخزن",symbol:"↩"},
 {screen:"expenses",fr:"Dépenses",ar:"المصاريف",symbol:"−"},
 {screen:"transfer",fr:"Transfert",ar:"تحويل",symbol:"⇄"},
 {screen:"close",fr:"Clôture",ar:"إغلاق الجولة",symbol:"✓"}
];
const P=palette;
export default function App(){
 const [lang,setLang]=useState<Language>("fr"),[truck,setTruck]=useState<1|2>(1),[screen,setScreen]=useState<Screen>("home"),[client,setClient]=useState<string>(""),[quantities,setQuantities]=useState<Record<string,number>>({}),[search,setSearch]=useState(""),[review,setReview]=useState(false);
 const t=(fr:string,ar:string)=>label(lang,fr,ar);
 const rtl=lang==="ar", dirStyle=rtl?{writingDirection:"rtl" as const,textAlign:"right" as const}:undefined;
 const tr=trucks.find(x=>x.id===truck)!;
 const stock=(id:string)=>{const p=products.find(p=>p.id===id)!;return truck===1?p.truck1Packs:p.truck2Packs;};
 const total=useMemo(()=>products.reduce((sum,p)=>sum+(quantities[p.id]?packSaleLine(quantities[p.id],p.bottlesPerPack,p.salePriceBottle).amount:0),0),[quantities]);
 const title=screen==="home"?t("Accueil","الرئيسية"):t(menu.find(m=>m.screen===screen)!.fr,menu.find(m=>m.screen===screen)!.ar);
 const navigate=(s:Screen)=>{setScreen(s);setSearch("");setReview(false)};
 const chooseTruck=(n:1|2)=>{if(truck!==n){setTruck(n);setQuantities({});setClient("");setReview(false)}};
 const update=(id:string,change:number)=>setQuantities(old=>({...old,[id]:Math.min(stock(id),Math.max(0,(old[id]||0)+change))}));
 const canReview=Boolean(client)&&total>0;
 const txt=(v:string,style?:object)=><Text style={[styles.text,dirStyle,style]}>{v}</Text>;
 const chip=(value:string,active:boolean,action:()=>void)=><Pressable onPress={action} style={[styles.chip,active&&styles.chipActive]}><Text style={[styles.chipText,active&&styles.chipTextActive]}>{value}</Text></Pressable>;
 return <View style={[styles.root,{direction:rtl?"rtl":"ltr"}]}>
  <StatusBar style="light"/>
  <View style={styles.header}>
    <View style={styles.headRow}>
      <View style={styles.brand}><View style={styles.logo}><Text style={styles.logoText}>AW</Text></View><View><Text style={styles.brandName}>AW Distribution</Text><Text style={styles.brandSub}>{t("Espace chauffeur","فضاء السائق")}</Text></View></View>
      <Pressable accessibilityRole="button" accessibilityLabel={t("Changer de langue","تغيير اللغة")} onPress={()=>setLang(lang==="fr"?"ar":"fr")} style={styles.lang}><Text style={styles.langText}>{rtl?"FR":"العربية"}</Text></Pressable>
    </View>
    <View style={styles.titleRow}>{screen!=="home"&&<Pressable accessibilityLabel={t("Retour","عودة")} onPress={()=>navigate("home")} style={styles.back}><Text style={styles.backText}>{rtl?"→":"←"}</Text></Pressable>}<Text style={[styles.screenTitle,dirStyle]}>{title}</Text></View>
  </View>
  <ScrollView style={styles.scroll} contentContainerStyle={styles.content} keyboardShouldPersistTaps="handled">
    <View style={styles.demo}><Text style={[styles.demoText,dirStyle]}>{t("MODE DÉMO · données fictives, aucune opération réelle","وضع تجريبي · بيانات افتراضية دون معاملات حقيقية")}</Text></View>
    {screen==="home"&&<>
     <View style={styles.row}>{txt(t("Camion de démonstration","شاحنة التجربة"),styles.sectionSmall)}<View style={styles.chips}>{chip("01",truck===1,()=>chooseTruck(1))}{chip("02",truck===2,()=>chooseTruck(2))}</View></View>
     <View style={styles.truckCard}>
      <View style={styles.row}><View>{txt(tr.name,styles.truckTitle)}{txt(t("Journée ouverte","الجولة مفتوحة"),styles.lightText)}</View><View style={styles.statusPill}><Text style={styles.statusText}>{t("Démo","تجريبي")}</Text></View></View>
      <View style={styles.metrics}><View style={styles.metric}>{txt(t("Stock packs","المخزون"),styles.lightText)}{txt(String(tr.stockPacks),styles.metricValue)}</View><View style={styles.metric}>{txt(t("Ventes","المبيعات"),styles.lightText)}{txt(formatMoney(tr.sales),styles.metricValue)}</View><View style={styles.metric}>{txt(t("Encaissé","المقبوض"),styles.lightText)}{txt(formatMoney(tr.received),styles.metricValue)}</View></View>
     </View>
     {txt(t("Opérations","العمليات"),styles.sectionTitle)}
     <View style={styles.menu}>{menu.map(m=><Pressable key={m.screen} accessibilityRole="button" onPress={()=>navigate(m.screen)} style={[styles.tile,m.primary&&styles.tilePrimary]}><View style={[styles.tileIcon,m.primary&&styles.iconPrimary]}><Text style={[styles.tileSymbol,m.primary&&styles.primarySymbol]}>{m.symbol}</Text></View>{txt(t(m.fr,m.ar),styles.tileTitle)}</Pressable>)}</View>
    </>}
    {screen==="stock"&&<>
      <TextInput accessibilityLabel={t("Rechercher un produit","البحث عن منتج")} value={search} onChangeText={setSearch} placeholder={t("Rechercher un produit…","ابحث عن منتج…")} placeholderTextColor={P.muted} style={[styles.input,dirStyle]}/>
      {products.filter(p=>(p.brand+" "+p.name).toLowerCase().includes(search.toLowerCase())).map(p=><View key={p.id} style={styles.listItem}><View style={styles.productLetter}><Text style={styles.productLetterText}>{p.brand[0]}</Text></View><View style={styles.flex}>{txt(p.brand,styles.bold)}{txt(p.name,styles.muted)}</View><View>{txt(String(stock(p.id)),styles.stockValue)}{txt("packs",styles.muted)}</View></View>)}
      {!products.some(p=>(p.brand+" "+p.name).toLowerCase().includes(search.toLowerCase()))&&txt(t("Aucun produit","لا توجد منتجات"),styles.muted)}
    </>}
    {screen==="clients"&&<>
      <TextInput accessibilityLabel={t("Rechercher un client","البحث عن حريف")} value={search} onChangeText={setSearch} placeholder={t("Rechercher un client…","ابحث عن حريف…")} placeholderTextColor={P.muted} style={[styles.input,dirStyle]}/>
      {customers.filter(c=>(c.name+" "+c.area).toLowerCase().includes(search.toLowerCase())).map(c=><View key={c.id} style={styles.listItem}><View style={styles.flex}>{txt(c.name,styles.bold)}{txt(c.area,styles.muted)}</View><View>{txt(t("Solde dû","الدين"),styles.muted)}{txt(formatMoney(c.debt),styles.stockValue)}</View></View>)}
      {!customers.some(c=>(c.name+" "+c.area).toLowerCase().includes(search.toLowerCase()))&&txt(t("Aucun client","لا يوجد حريف"),styles.muted)}
    </>}
    {screen==="sale"&&<>
      {txt(t("Brouillon de vente","مسودة بيع"),styles.sectionTitle)}
      {txt(t("Sélectionner le client","اختيار الحريف"),styles.sectionSmall)}
      <View style={styles.card}>{customers.map(c=><Pressable key={c.id} onPress={()=>{setClient(c.id);setReview(false)}} style={[styles.customerChoice,client===c.id&&styles.customerActive]}>{txt(c.name,styles.bold)}{txt(client===c.id?"✓":t("Choisir","اختيار"),styles.muted)}</Pressable>)}</View>
      {txt(t("Produits · quantité en packs","المنتجات · الكمية بالحزم"),styles.sectionSmall)}
      {products.map(p=><View key={p.id} style={styles.listItem}><View style={styles.flex}>{txt(p.brand+" • "+p.sizeMl/1000+" L",styles.bold)}{txt(formatMoney(p.salePriceBottle)+t(" / bouteille"," / قارورة"),styles.muted)}{txt(t("Disponible : ","المتوفر: ")+stock(p.id),styles.muted)}</View><View style={styles.counter}><Pressable accessibilityLabel={t("Diminuer ","إنقاص ")+p.brand} style={styles.counterButton} onPress={()=>{update(p.id,-1);setReview(false)}}><Text style={styles.counterSign}>−</Text></Pressable><Text style={styles.counterValue}>{quantities[p.id]||0}</Text><Pressable accessibilityLabel={t("Augmenter ","زيادة ")+p.brand} style={styles.counterButton} onPress={()=>{update(p.id,1);setReview(false)}}><Text style={styles.counterSign}>+</Text></Pressable></View></View>)}
      <View style={styles.card}><View style={styles.row}>{txt(t("Total estimé","المجموع التقديري"),styles.bold)}{txt(formatMoney(total),styles.total)}</View>{txt(t("Montant illustratif avant validation serveur et fiscale.","مبلغ توضيحي قبل تحقق الخادم والضرائب."),styles.muted)}</View>
      <Pressable accessibilityRole="button" disabled={!canReview} onPress={()=>setReview(true)} style={[styles.primaryButton,!canReview&&styles.disabled]}><Text style={styles.buttonText}>{t("Voir le brouillon","عرض المسودة")}</Text></Pressable>
      {review&&<View style={styles.card}><Text style={styles.sectionTitle}>{t("Aperçu du brouillon","معاينة المسودة")}</Text>{txt(customers.find(c=>c.id===client)?.name||"",styles.bold)}{products.filter(p=>quantities[p.id]).map(p=><View key={p.id} style={styles.row}>{txt(p.brand+" × "+(quantities[p.id]*p.bottlesPerPack)+t(" bouteilles · "," قارورة · ")+formatMoney(p.salePriceBottle)+t("/btl","/قارورة"))}{txt(formatMoney(packSaleLine(quantities[p.id],p.bottlesPerPack,p.salePriceBottle).amount))}</View>)}<View style={styles.divider}/><View style={styles.row}>{txt(t("Total","المجموع"),styles.bold)}{txt(formatMoney(total),styles.total)}</View>{txt(t("Aucun stock, aucune dette ni facture officielle ne sera créé.","لن يتغير المخزون أو الدين ولن تصدر فاتورة رسمية."),styles.muted)}<Pressable style={styles.secondaryButton} onPress={()=>Alert.alert(t("Effacer le brouillon ?","مسح المسودة؟"),"",[{text:t("Annuler","إلغاء"),style:"cancel"},{text:t("Effacer","مسح"),onPress:()=>{setQuantities({});setClient("");setReview(false)}}])}><Text style={styles.secondaryText}>{t("Effacer le brouillon","مسح المسودة")}</Text></Pressable></View>}
    </>}
    {["collection","load","return","expenses","transfer","close"].includes(screen)&&<View style={styles.placeholder}><View style={styles.tileIcon}><Text style={styles.tileSymbol}>{menu.find(m=>m.screen===screen)?.symbol}</Text></View>{txt(title,styles.sectionTitle)}{txt(t("Cette opération sera activée après l’intégration du serveur et les tests de sécurité et de cohérence.","سيتم تفعيل العملية بعد ربط الخادم واختبار أمان البيانات وتطابقها."),styles.muted)}<Pressable style={styles.secondaryButton} onPress={()=>navigate("home")}><Text style={styles.secondaryText}>{t("Retour à l’accueil","عودة للرئيسية")}</Text></Pressable></View>}
    <Text style={styles.foot}>AW Distribution · v0.1.0</Text>
  </ScrollView>
 </View>
}
const styles=StyleSheet.create({
 root:{flex:1,backgroundColor:P.navy,paddingTop:NativeStatusBar.currentHeight||0},
 header:{backgroundColor:P.navy,paddingHorizontal:17,paddingTop:14,paddingBottom:18},
 headRow:{flexDirection:"row",alignItems:"center",justifyContent:"space-between",gap:10},
 brand:{flexDirection:"row",alignItems:"center",gap:10},
 logo:{backgroundColor:P.white,borderRadius:9,width:40,height:40,alignItems:"center",justifyContent:"center"},
 logoText:{fontSize:21,fontWeight:"900",color:P.navy,letterSpacing:-2},
 brandName:{fontSize:16,fontWeight:"700",color:P.white},
 brandSub:{fontSize:11,color:"#B1CDD3"},
 lang:{padding:9,borderColor:"#426C7A",borderWidth:1,borderRadius:7},
 langText:{color:P.white,fontWeight:"700",fontSize:12},
 titleRow:{flexDirection:"row",alignItems:"center",gap:12,marginTop:24},
 screenTitle:{fontSize:25,fontWeight:"700",color:P.white,flex:1},
 back:{padding:6},backText:{fontSize:25,color:P.white},
 scroll:{flex:1,backgroundColor:P.background},content:{padding:16,gap:14,paddingBottom:30},
 text:{fontSize:14,color:P.ink},muted:{fontSize:12,color:P.muted,lineHeight:18},bold:{fontWeight:"700"},
 demo:{backgroundColor:"#FFF2DB",padding:11,borderRadius:8,borderWidth:1,borderColor:"#F0D5A4"},
 demoText:{color:"#8A590F",fontSize:11,fontWeight:"600",lineHeight:16},
 row:{flexDirection:"row",alignItems:"center",justifyContent:"space-between",gap:8},
 chips:{flexDirection:"row",gap:8},
 chip:{paddingVertical:7,paddingHorizontal:14,borderRadius:7,borderWidth:1,borderColor:P.line,backgroundColor:P.white},
 chipActive:{backgroundColor:P.teal,borderColor:P.teal},chipText:{fontSize:13,fontWeight:"700",color:P.navy},chipTextActive:{color:P.white},
 truckCard:{backgroundColor:P.navy,padding:16,borderRadius:14,gap:14},
 truckTitle:{fontSize:22,fontWeight:"700",color:P.white},
 lightText:{color:"#B7D2DA",fontSize:11},
 statusPill:{backgroundColor:"#D7F1EE",borderRadius:6,paddingVertical:5,paddingHorizontal:10},
 statusText:{color:P.green,fontWeight:"700",fontSize:12},
 metrics:{flexDirection:"row",justifyContent:"space-between",gap:7,borderTopColor:"#416674",borderTopWidth:1,paddingTop:13},
 metric:{flex:1,gap:5},metricValue:{fontSize:13,color:P.white,fontWeight:"700",fontVariant:["tabular-nums"]},
 sectionTitle:{fontWeight:"700",fontSize:19,color:P.navy},sectionSmall:{fontSize:13,fontWeight:"700",color:P.navy},
 menu:{flexDirection:"row",flexWrap:"wrap",justifyContent:"space-between",gap:10},
 tile:{width:"48%",minHeight:99,padding:12,backgroundColor:P.white,borderColor:P.line,borderWidth:1,borderRadius:12,gap:9},
 tilePrimary:{backgroundColor:"#E4F3F4",borderColor:"#ABD8D9"},
 tileIcon:{height:35,width:35,alignItems:"center",justifyContent:"center",backgroundColor:"#E9F4F5",borderRadius:8},
 iconPrimary:{backgroundColor:P.teal},tileSymbol:{color:P.teal,fontWeight:"700",fontSize:22},primarySymbol:{color:P.white},tileTitle:{fontSize:14,fontWeight:"700",color:P.navy},
 listItem:{padding:12,backgroundColor:P.white,borderColor:P.line,borderWidth:1,borderRadius:10,flexDirection:"row",alignItems:"center",gap:11},
 flex:{flex:1,gap:3},productLetter:{backgroundColor:"#E9F4F5",width:36,height:36,borderRadius:9,alignItems:"center",justifyContent:"center"},productLetterText:{fontWeight:"700",color:P.teal,fontSize:16},
 stockValue:{fontSize:16,fontWeight:"700",color:P.teal,fontVariant:["tabular-nums"]},
 input:{padding:12,fontSize:14,borderColor:P.line,borderWidth:1,borderRadius:8,backgroundColor:P.white,color:P.ink},
 card:{padding:14,backgroundColor:P.white,borderColor:P.line,borderWidth:1,borderRadius:10,gap:10},
 customerChoice:{padding:10,flexDirection:"row",justifyContent:"space-between",alignItems:"center",borderRadius:7,borderWidth:1,borderColor:P.line,gap:8},customerActive:{backgroundColor:"#E5F4F4",borderColor:P.teal},
 counter:{flexDirection:"row",alignItems:"center",gap:7},counterButton:{width:32,height:32,backgroundColor:"#E9F4F5",borderRadius:7,alignItems:"center",justifyContent:"center"},counterSign:{color:P.teal,fontSize:22,fontWeight:"700"},counterValue:{minWidth:18,textAlign:"center",fontWeight:"700",color:P.navy},
 total:{color:P.teal,fontSize:20,fontWeight:"700"},primaryButton:{backgroundColor:P.teal,padding:15,borderRadius:9,alignItems:"center"},buttonText:{color:P.white,fontWeight:"700",fontSize:15},disabled:{opacity:.45},
 secondaryButton:{borderColor:P.teal,borderWidth:1,borderRadius:8,padding:12,alignItems:"center"},secondaryText:{color:P.teal,fontWeight:"700"},divider:{height:1,backgroundColor:P.line},
 placeholder:{padding:22,backgroundColor:P.white,borderColor:P.line,borderWidth:1,borderRadius:12,gap:15,alignItems:"center"},
 foot:{color:P.muted,fontSize:11,textAlign:"center",marginTop:10}
});
