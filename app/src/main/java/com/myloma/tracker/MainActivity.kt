package com.myloma.tracker

import android.content.Context
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Medication
import androidx.compose.material.icons.filled.Timeline
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

data class Cbc(val date:String, val hb:String="", val wbc:String="", val anc:String="", val platelets:String="", val note:String="")
data class Treatment(val date:String, val name:String, val dose:String="", val note:String="")

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) { super.onCreate(savedInstanceState); setContent { TrackerApp(this) } }
}

private val ink = Color(0xFF17233B)
private val teal = Color(0xFF087E83)
private val pale = Color(0xFFF3F7F8)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TrackerApp(context: Context) {
    val prefs = remember { context.getSharedPreferences("myeloma_tracker", Context.MODE_PRIVATE) }
    var cbc by remember { mutableStateOf(loadCbc(prefs)) }
    var treatments by remember { mutableStateOf(loadTreatments(prefs)) }
    var tab by remember { mutableIntStateOf(0) }
    var showCbc by remember { mutableStateOf(false) }
    var showTreatment by remember { mutableStateOf(false) }
    var exportText by remember { mutableStateOf<String?>(null) }

    MaterialTheme(colorScheme = lightColorScheme(primary=teal, secondary=ink, background=pale, surface=Color.White)) {
        Scaffold(containerColor=pale, topBar={
            TopAppBar(title={ Column { Text("Myeloma Tracker", fontWeight=FontWeight.Bold, color=ink); Text("Personal treatment & blood-count journal", fontSize=12.sp, color=Color.Gray) } },
                actions={ IconButton(onClick={ exportText=exportJson(cbc,treatments) }) { Icon(Icons.Default.Download,"Export backup", tint=teal) } })
        }, bottomBar={
            NavigationBar {
                NavigationBarItem(selected=tab==0,onClick={tab=0},icon={Icon(Icons.Default.Timeline,null)},label={Text("Overview")})
                NavigationBarItem(selected=tab==1,onClick={tab=1},icon={Icon(Icons.Default.Favorite,null)},label={Text("CBC")})
                NavigationBarItem(selected=tab==2,onClick={tab=2},icon={Icon(Icons.Default.Medication,null)},label={Text("Treatment")})
            }
        }, floatingActionButton={
            if(tab==1 || tab==2) FloatingActionButton(onClick={if(tab==1) showCbc=true else showTreatment=true}, containerColor=teal, contentColor=Color.White) { Icon(Icons.Default.Add,"Add record") }
        }) { padding ->
            when(tab) {
                0 -> Overview(cbc,treatments,Modifier.padding(padding), onCbc={tab=1}, onTreatment={tab=2})
                1 -> CbcScreen(cbc,Modifier.padding(padding), onAdd={showCbc=true}, onDelete={ item -> cbc=cbc-item; saveCbc(prefs,cbc) })
                else -> TreatmentScreen(treatments,Modifier.padding(padding), onAdd={showTreatment=true}, onDelete={ item -> treatments=treatments-item; saveTreatments(prefs,treatments) })
            }
        }
        if(showCbc) CbcDialog(onDismiss={showCbc=false}, onSave={item-> cbc=(cbc+item).sortedByDescending{it.date}; saveCbc(prefs,cbc); showCbc=false})
        if(showTreatment) TreatmentDialog(onDismiss={showTreatment=false}, onSave={item-> treatments=(treatments+item).sortedByDescending{it.date}; saveTreatments(prefs,treatments); showTreatment=false})
        exportText?.let { json -> AlertDialog(onDismissRequest={exportText=null}, title={Text("Backup JSON")}, text={Text("Your backup is ready. Copy the JSON below and save it somewhere safe.\n\n"+json.take(1800), fontSize=11.sp)}, confirmButton={TextButton(onClick={ val clipboard= context.getSystemService(Context.CLIPBOARD_SERVICE) as android.content.ClipboardManager; clipboard.setPrimaryClip(android.content.ClipData.newPlainText("Myeloma Tracker backup",json)); exportText=null }){Text("Copy")}}, dismissButton={TextButton(onClick={exportText=null}){Text("Close")}}) }
    }
}

@Composable
fun Overview(cbc:List<Cbc>, treatments:List<Treatment>, modifier:Modifier, onCbc:()->Unit, onTreatment:()->Unit) {
    LazyColumn(modifier.fillMaxSize().padding(16.dp), verticalArrangement=Arrangement.spacedBy(14.dp)) {
        item { Text("Your health timeline", fontSize=23.sp, fontWeight=FontWeight.Bold, color=ink); Text("Track results over time. Enter values exactly as shown on laboratory reports.", color=Color.Gray, fontSize=13.sp) }
        item { Row(horizontalArrangement=Arrangement.spacedBy(10.dp)) {
            MetricCard("CBC records",cbc.size.toString(),Modifier.weight(1f))
            MetricCard("Treatment entries",treatments.size.toString(),Modifier.weight(1f))
        } }
        item { Card(colors=CardDefaults.cardColors(containerColor=Color(0xFFE5F2F1))) { Column(Modifier.padding(16.dp)) { Text("Clinical reminder",fontWeight=FontWeight.Bold,color=ink); Spacer(Modifier.height(6.dp)); Text("CBC trends can show blood-count changes and treatment effects, but CBC alone cannot establish whether myeloma is responding. Review disease markers (such as SPEP/M-protein, free light chains), kidney function, calcium and clinical findings with the treating team.",fontSize=13.sp,color=ink) } } }
        item { Text("Recent CBC trend",fontWeight=FontWeight.Bold,fontSize=18.sp,color=ink) }
        item { if(cbc.isEmpty()) EmptyState("No CBC results yet","Add a blood test to start your trend.") else TrendCard(cbc) }
        item { Text("Recent activity",fontWeight=FontWeight.Bold,fontSize=18.sp,color=ink) }
        items((cbc.map{"CBC • ${it.date}"}+treatments.map{"${it.name} • ${it.date}"}).take(6)) { Text(it,Modifier.fillMaxWidth().background(Color.White,RoundedCornerShape(12.dp)).padding(14.dp),color=ink) }
        item { Text("Historical dates recovered from your earlier notes are not pre-filled with lab values. Add the original report values to avoid inaccurate records.",fontSize=12.sp,color=Color.Gray) }
    }
}

@Composable fun MetricCard(label:String,value:String,modifier:Modifier=Modifier) { Card(modifier,colors=CardDefaults.cardColors(containerColor=Color.White)) { Column(Modifier.padding(16.dp)) { Text(value,fontSize=27.sp,fontWeight=FontWeight.Bold,color=teal); Text(label,color=Color.Gray,fontSize=12.sp) } } }

@Composable fun TrendCard(records:List<Cbc>) {
    val points=records.reversed().mapNotNull{it.hb.toFloatOrNull()}
    Column(Modifier.fillMaxWidth().background(Color.White,RoundedCornerShape(16.dp)).padding(16.dp)) {
        Text("Hemoglobin (g/dL)",fontWeight=FontWeight.SemiBold,color=ink)
        if(points.size<2) Text("Enter at least two hemoglobin values to display a trend.",fontSize=12.sp,color=Color.Gray,modifier=Modifier.padding(vertical=24.dp))
        else Canvas(Modifier.fillMaxWidth().height(120.dp)) {
            val min=points.minOrNull()!!; val max=points.maxOrNull()!!; val range=(max-min).coerceAtLeast(0.1f)
            val path=Path()
            points.forEachIndexed { i,v -> val x= size.width*i/(points.size-1); val y=size.height-(v-min)/range*size.height
                if(i==0) path.moveTo(x,y) else path.lineTo(x,y)
            }
            drawPath(path,teal,style=androidx.compose.ui.graphics.drawscope.Stroke(width=4.dp.toPx()))
        }
        Text("Only records with a numeric Hb value are plotted. This chart is not a diagnosis.",fontSize=11.sp,color=Color.Gray)
    }
}

@Composable fun CbcScreen(records:List<Cbc>,modifier:Modifier,onAdd:()->Unit,onDelete:(Cbc)->Unit) {
    LazyColumn(modifier.fillMaxSize().padding(16.dp),verticalArrangement=Arrangement.spacedBy(10.dp)) {
        item { Text("Complete blood count",fontSize=22.sp,fontWeight=FontWeight.Bold,color=ink); Text("Units should match your laboratory report.",fontSize=12.sp,color=Color.Gray) }
        if(records.isEmpty()) item { EmptyState("No CBC records","Tap + to enter a result.") }
        items(records) { r -> Card(colors=CardDefaults.cardColors(containerColor=Color.White)) { Column(Modifier.padding(14.dp)) {
            Row(verticalAlignment=Alignment.CenterVertically) { Text(r.date,fontWeight=FontWeight.Bold,color=ink,modifier=Modifier.weight(1f)); TextButton(onClick={onDelete(r)}){Text("Delete",color=Color(0xFFB3261E))} }
            Text("Hb: ${r.hb.ifBlank{"—"}}   WBC: ${r.wbc.ifBlank{"—"}}",color=ink)
            Text("ANC: ${r.anc.ifBlank{"—"}}   Platelets: ${r.platelets.ifBlank{"—"}}",color=ink)
            if(r.note.isNotBlank()) Text(r.note,fontSize=12.sp,color=Color.Gray)
        } } }
        item { OutlinedButton(onClick=onAdd,modifier=Modifier.fillMaxWidth()){Text("Add CBC result")} }
    }
}
@Composable fun TreatmentScreen(records:List<Treatment>,modifier:Modifier,onAdd:()->Unit,onDelete:(Treatment)->Unit) {
    LazyColumn(modifier.fillMaxSize().padding(16.dp),verticalArrangement=Arrangement.spacedBy(10.dp)) {
        item { Text("Treatment history",fontSize=22.sp,fontWeight=FontWeight.Bold,color=ink); Text("Record the medicine, date and prescribed dose from the care plan.",fontSize=12.sp,color=Color.Gray) }
        if(records.isEmpty()) item { EmptyState("No treatment entries","Tap + to record an injection or medication.") }
        items(records) { r -> Card(colors=CardDefaults.cardColors(containerColor=Color.White)) { Column(Modifier.padding(14.dp)) {
            Row(verticalAlignment=Alignment.CenterVertically) { Text(r.name,fontWeight=FontWeight.Bold,color=ink,modifier=Modifier.weight(1f)); TextButton(onClick={onDelete(r)}){Text("Delete",color=Color(0xFFB3261E))} }
            Text(r.date+"  •  "+r.dose.ifBlank{"Dose not entered"},color=teal)
            if(r.note.isNotBlank()) Text(r.note,fontSize=12.sp,color=Color.Gray)
        } } }
        item { OutlinedButton(onClick=onAdd,modifier=Modifier.fillMaxWidth()){Text("Add treatment")} }
    }
}
@Composable fun EmptyState(title:String,subtitle:String) { Column(Modifier.fillMaxWidth().background(Color.White,RoundedCornerShape(14.dp)).padding(22.dp),horizontalAlignment=Alignment.CenterHorizontally) { Text(title,fontWeight=FontWeight.Bold,color=ink); Text(subtitle,color=Color.Gray,fontSize=12.sp) } }

@Composable fun CbcDialog(onDismiss:()->Unit,onSave:(Cbc)->Unit) {
    var date by remember{mutableStateOf(today())}; var hb by remember{mutableStateOf("")}; var wbc by remember{mutableStateOf("")}; var anc by remember{mutableStateOf("")}; var plt by remember{mutableStateOf("")}; var note by remember{mutableStateOf("")}
    AlertDialog(onDismissRequest=onDismiss,title={Text("Add CBC result")},text={Column(verticalArrangement=Arrangement.spacedBy(7.dp)) {
        Field("Date (YYYY-MM-DD)",date){date=it}; Field("Hemoglobin (g/dL)",hb){hb=it}; Field("WBC (×10⁹/L)",wbc){wbc=it}; Field("ANC (×10⁹/L)",anc){anc=it}; Field("Platelets (×10⁹/L)",plt){plt=it}; Field("Notes",note){note=it}
    }},confirmButton={TextButton(onClick={onSave(Cbc(date,hb,wbc,anc,plt,note))},enabled=date.isNotBlank()){Text("Save")}},dismissButton={TextButton(onClick=onDismiss){Text("Cancel")}})
}
@Composable fun TreatmentDialog(onDismiss:()->Unit,onSave:(Treatment)->Unit) {
    var date by remember{mutableStateOf(today())}; var name by remember{mutableStateOf("Cyclophosphamide")}; var dose by remember{mutableStateOf("")}; var note by remember{mutableStateOf("")}
    AlertDialog(onDismissRequest=onDismiss,title={Text("Add treatment")},text={Column(verticalArrangement=Arrangement.spacedBy(7.dp)) { Field("Date (YYYY-MM-DD)",date){date=it}; Field("Medicine / treatment",name){name=it}; Field("Dose (as prescribed)",dose){dose=it}; Field("Notes",note){note=it} }},confirmButton={TextButton(onClick={onSave(Treatment(date,name,dose,note))},enabled=date.isNotBlank()&&name.isNotBlank()){Text("Save")}},dismissButton={TextButton(onClick=onDismiss){Text("Cancel")}})
}
@Composable fun Field(label:String,value:String,onChange:(String)->Unit) { OutlinedTextField(value=value,onValueChange=onChange,label={Text(label,fontSize=11.sp)},singleLine=true,modifier=Modifier.fillMaxWidth(),keyboardOptions=KeyboardOptions(keyboardType=KeyboardType.Text)) }

fun today()=SimpleDateFormat("yyyy-MM-dd",Locale.US).format(Date())
fun loadCbc(prefs:android.content.SharedPreferences):List<Cbc> = try { val a=JSONArray(prefs.getString("cbc","[]")); (0 until a.length()).map { val o=a.getJSONObject(it); Cbc(o.optString("date"),o.optString("hb"),o.optString("wbc"),o.optString("anc"),o.optString("platelets"),o.optString("note")) } } catch(_:Exception){ emptyList() }
fun saveCbc(prefs:android.content.SharedPreferences,list:List<Cbc>) { val a=JSONArray(); list.forEach { a.put(JSONObject().put("date",it.date).put("hb",it.hb).put("wbc",it.wbc).put("anc",it.anc).put("platelets",it.platelets).put("note",it.note)) }; prefs.edit().putString("cbc",a.toString()).apply() }
fun loadTreatments(prefs:android.content.SharedPreferences):List<Treatment> = try { val a=JSONArray(prefs.getString("treatments","[]")); (0 until a.length()).map { val o=a.getJSONObject(it); Treatment(o.optString("date"),o.optString("name"),o.optString("dose"),o.optString("note")) } } catch(_:Exception){ emptyList() }
fun saveTreatments(prefs:android.content.SharedPreferences,list:List<Treatment>) { val a=JSONArray(); list.forEach { a.put(JSONObject().put("date",it.date).put("name",it.name).put("dose",it.dose).put("note",it.note)) }; prefs.edit().putString("treatments",a.toString()).apply() }
fun exportJson(cbc:List<Cbc>,treatments:List<Treatment>)=JSONObject().put("app","Myeloma Tracker").put("exportedAt",today()).put("cbc",JSONArray().also{a->cbc.forEach{a.put(JSONObject().put("date",it.date).put("hb",it.hb).put("wbc",it.wbc).put("anc",it.anc).put("platelets",it.platelets).put("note",it.note))}}).put("treatments",JSONArray().also{a->treatments.forEach{a.put(JSONObject().put("date",it.date).put("name",it.name).put("dose",it.dose).put("note",it.note))}}).toString(2)
