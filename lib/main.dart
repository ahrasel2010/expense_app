import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  runApp(ExpenseProApp());
}

class ExpenseProApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.orange, primary: Colors.orange[800]!),
      ),
      home: AuthWrapper(),
    );
  }
}

class AuthWrapper extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.hasData) return DashboardPage();
        return LoginPage();
      },
    );
  }
}

// --- ১. লগইন এবং রেজিস্ট্রেশন ---
class LoginPage extends StatefulWidget {
  @override
  _LoginPageState createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _confirmPass = TextEditingController();
  bool isLogin = true;
  bool showPass = false;

  void _handleAuth() async {
    try {
      if (isLogin) {
        await FirebaseAuth.instance.signInWithEmailAndPassword(email: _email.text.trim(), password: _pass.text.trim());
      } else {
        if (_pass.text != _confirmPass.text) {
          _showSnack("পাসওয়ার্ড মেলেনি");
          return;
        }
        await FirebaseAuth.instance.createUserWithEmailAndPassword(email: _email.text.trim(), password: _pass.text.trim());
      }
    } catch (e) {
      _showSnack("ভুল হয়েছে! সঠিক তথ্য দিন");
    }
  }

  void _showSnack(String msg) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Padding(
        padding: EdgeInsets.all(25),
        child: Center(
          child: SingleChildScrollView(
            child: Column(
              children: [
                Icon(Icons.account_balance_wallet, size: 80, color: Colors.orange[800]),
                SizedBox(height: 20),
                Text(isLogin ? "লগইন করুন" : "নতুন অ্যাকাউন্ট", style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                SizedBox(height: 20),
                TextField(controller: _email, decoration: InputDecoration(labelText: "ইমেইল", border: OutlineInputBorder())),
                SizedBox(height: 15),
                TextField(
                  controller: _pass,
                  obscureText: !showPass,
                  decoration: InputDecoration(
                    labelText: "পাসওয়ার্ড",
                    border: OutlineInputBorder(),
                    suffixIcon: IconButton(icon: Icon(showPass ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => showPass = !showPass)),
                  ),
                ),
                if (!isLogin) ...[
                  SizedBox(height: 15),
                  TextField(controller: _confirmPass, obscureText: true, decoration: InputDecoration(labelText: "পাসওয়ার্ড পুনরায় দিন", border: OutlineInputBorder())),
                ],
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(onPressed: () => FirebaseAuth.instance.sendPasswordResetEmail(email: _email.text.trim()).then((_) => _showSnack("রিসেট লিংক পাঠানো হয়েছে")), child: Text("পাসওয়ার্ড ভুলে গেছেন?")),
                ),
                ElevatedButton(onPressed: _handleAuth, style: ElevatedButton.styleFrom(backgroundColor: Colors.orange[800], foregroundColor: Colors.white, minimumSize: Size(double.infinity, 50)), child: Text(isLogin ? "লগইন" : "রেজিস্ট্রেশন")),
                TextButton(onPressed: () => setState(() => isLogin = !isLogin), child: Text(isLogin ? "নতুন অ্যাকাউন্ট খুলুন" : "লগইন করুন")),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// --- ২. ড্যাশবোর্ড ---
class DashboardPage extends StatefulWidget {
  @override
  _DashboardPageState createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  final user = FirebaseAuth.instance.currentUser;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text("হিসাব গ্রুপ", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.orange[800],
        actions: [IconButton(icon: Icon(Icons.settings, color: Colors.white), onPressed: () => _showSettings())],
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance.collection('groups').where('userId', isEqualTo: user?.uid).snapshots(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) return Center(child: CircularProgressIndicator());
          return ListView.builder(
            itemCount: snapshot.data!.docs.length,
            itemBuilder: (context, index) {
              var group = snapshot.data!.docs[index];
              return Container(
                margin: EdgeInsets.symmetric(horizontal: 15, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(15),
                  boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 6, offset: Offset(0, 3))],
                ),
                child: ListTile(
                  leading: CircleAvatar(backgroundColor: Colors.orange[50], child: Icon(Icons.folder, color: Colors.orange[800])),
                  title: Text(group['name'], style: TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text("মোট ব্যালেন্স: ৳ ${group['total']}"),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (c) => GroupDetailPage(groupId: group.id, groupName: group['name']))),
                  onLongPress: () => _editDeleteDialog(group.id, group['name']),
                ),
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton(backgroundColor: Colors.orange[800], foregroundColor: Colors.white, child: Icon(Icons.add), onPressed: () => _addGroupDialog()),
    );
  }

  void _addGroupDialog() {
    var controller = TextEditingController();
    showDialog(context: context, builder: (c) => AlertDialog(
      title: Text("নতুন গ্রুপ তৈরি"),
      content: TextField(controller: controller, decoration: InputDecoration(hintText: "গ্রুপের নাম দিন")),
      actions: [ElevatedButton(onPressed: () {
        FirebaseFirestore.instance.collection('groups').add({'name': controller.text, 'total': 0, 'userId': user?.uid});
        Navigator.pop(context);
      }, child: Text("সেভ"))],
    ));
  }

  void _editDeleteDialog(String id, String oldName) {
    var controller = TextEditingController(text: oldName);
    showDialog(context: context, builder: (c) => AlertDialog(
      title: Text("ম্যানেজ গ্রুপ"),
      content: TextField(controller: controller),
      actions: [
        TextButton(onPressed: () => FirebaseFirestore.instance.collection('groups').doc(id).delete().then((_) => Navigator.pop(context)), child: Text("ডিলিট", style: TextStyle(color: Colors.red))),
        ElevatedButton(onPressed: () => FirebaseFirestore.instance.collection('groups').doc(id).update({'name': controller.text}).then((_) => Navigator.pop(context)), child: Text("আপডেট")),
      ],
    ));
  }

  void _showSettings() {
    showModalBottomSheet(context: context, builder: (c) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.all(20.0),
          child: Text("ইউজার: ${user?.email}", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        ),
        Divider(),
        ListTile(leading: Icon(Icons.logout, color: Colors.red), title: Text("লগআউট"), onTap: () {
          FirebaseAuth.instance.signOut();
          Navigator.pop(context);
        }),
        SizedBox(height: 20),
      ],
    ));
  }
}

// --- ৩. গ্রুপ ডিটেইল (নতুন UI সহ) ---
class GroupDetailPage extends StatefulWidget {
  final String groupId;
  final String groupName;
  GroupDetailPage({required this.groupId, required this.groupName});

  @override
  _GroupDetailPageState createState() => _GroupDetailPageState();
}

class _GroupDetailPageState extends State<GroupDetailPage> {
  final _title = TextEditingController();
  final _amt = TextEditingController();
  stt.SpeechToText _speech = stt.SpeechToText();
  Set<String> selectedEntries = {};
  bool isSelectionMode = false;

  void _addOrUpdateEntry({String? entryId, bool? oldType, double? oldAmount, required bool isBill}) async {
    if (_amt.text.isEmpty) return;
    double amount = double.parse(_amt.text);
    
    if (entryId == null) {
      await FirebaseFirestore.instance.collection('groups').doc(widget.groupId).collection('entries').add({
        'title': _title.text,
        'amount': amount,
        'isPayment': isBill,
        'time': DateFormat('dd-MM-yyyy hh:mm a').format(DateTime.now()),
        'timestamp': FieldValue.serverTimestamp(),
      });
      FirebaseFirestore.instance.collection('groups').doc(widget.groupId).update({'total': FieldValue.increment(isBill ? -amount : amount)});
    } else {
      // Reverse old calculation then apply new
      double reverse = oldType! ? oldAmount! : -oldAmount!;
      FirebaseFirestore.instance.collection('groups').doc(widget.groupId).update({'total': FieldValue.increment(reverse + (isBill ? -amount : amount))});
      
      await FirebaseFirestore.instance.collection('groups').doc(widget.groupId).collection('entries').doc(entryId).update({
        'title': _title.text,
        'amount': amount,
        'isPayment': isBill,
      });
    }
    Navigator.pop(context);
    _title.clear(); _amt.clear();
  }

  void _deleteSelectedEntries() async {
    for (String id in selectedEntries) {
      var doc = await FirebaseFirestore.instance.collection('groups').doc(widget.groupId).collection('entries').doc(id).get();
      double amt = doc['amount'];
      bool isPay = doc['isPayment'];
      FirebaseFirestore.instance.collection('groups').doc(widget.groupId).update({'total': FieldValue.increment(isPay ? amt : -amt)});
      await FirebaseFirestore.instance.collection('groups').doc(widget.groupId).collection('entries').doc(id).delete();
    }
    setState(() { selectedEntries.clear(); isSelectionMode = false; });
  }

  void _listenVoice() async {
    bool available = await _speech.initialize();
    if (available) {
      _speech.listen(onResult: (val) => setState(() => _title.text = val.recognizedWords));
    }
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        if (isSelectionMode) { setState(() => isSelectionMode = false); return false; }
        return true;
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(isSelectionMode ? "${selectedEntries.length} সিলেক্টেড" : widget.groupName, style: TextStyle(color: Colors.white)),
          backgroundColor: Colors.orange[800],
          iconTheme: IconThemeData(color: Colors.white),
          actions: isSelectionMode ? [IconButton(icon: Icon(Icons.delete), onPressed: _deleteSelectedEntries)] : null,
        ),
        body: StreamBuilder<DocumentSnapshot>(
          stream: FirebaseFirestore.instance.collection('groups').doc(widget.groupId).snapshots(),
          builder: (context, snap) {
            if (!snap.hasData) return LinearProgressIndicator();
            return Column(
              children: [
                Container(
                  width: double.infinity, padding: EdgeInsets.all(25),
                  decoration: BoxDecoration(color: Colors.orange[800], borderRadius: BorderRadius.only(bottomLeft: Radius.circular(30), bottomRight: Radius.circular(30))),
                  child: Center(child: Text("মোট হিসাব: ৳ ${snap.data!['total']}", style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: Colors.white))),
                ),
                Expanded(
                  child: StreamBuilder<QuerySnapshot>(
                    stream: FirebaseFirestore.instance.collection('groups').doc(widget.groupId).collection('entries').orderBy('timestamp', descending: true).snapshots(),
                    builder: (context, entrySnap) {
                      if (!entrySnap.hasData) return Container();
                      return ListView(
                        padding: EdgeInsets.symmetric(vertical: 10),
                        children: entrySnap.data!.docs.map((e) {
                          bool isSelected = selectedEntries.contains(e.id);
                          bool isPay = e['isPayment'];
                          return Container(
                            margin: EdgeInsets.symmetric(horizontal: 15, vertical: 6),
                            decoration: BoxDecoration(
                              color: isSelected ? Colors.orange[50] : Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: isPay ? Colors.red.withOpacity(0.2) : Colors.green.withOpacity(0.2)),
                              boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 2))],
                            ),
                            child: ListTile(
                              onLongPress: () { setState(() { isSelectionMode = true; selectedEntries.add(e.id); }); },
                              onTap: () {
                                if (isSelectionMode) {
                                  setState(() { isSelected ? selectedEntries.remove(e.id) : selectedEntries.add(e.id); if (selectedEntries.isEmpty) isSelectionMode = false; });
                                } else {
                                  _showEntrySheet(entryId: e.id, title: e['title'], amount: e['amount'].toString(), wasPayment: isPay);
                                }
                              },
                              leading: isSelectionMode ? Icon(isSelected ? Icons.check_circle : Icons.radio_button_unchecked, color: Colors.orange) : Icon(isPay ? Icons.arrow_downward : Icons.arrow_upward, color: isPay ? Colors.red : Colors.green),
                              title: Text(e['title'], style: TextStyle(fontWeight: FontWeight.bold)),
                              subtitle: Text(e['time'], style: TextStyle(fontSize: 12)),
                              trailing: Text("${isPay ? '-' : '+'} ৳ ${e['amount']}", style: TextStyle(color: isPay ? Colors.red : Colors.green, fontWeight: FontWeight.bold, fontSize: 16)),
                            ),
                          );
                        }).toList(),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
        floatingActionButton: isSelectionMode ? null : FloatingActionButton(backgroundColor: Colors.orange[800], child: Icon(Icons.add, color: Colors.white), onPressed: () => _showEntrySheet()),
      ),
    );
  }

  void _showEntrySheet({String? entryId, String? title, String? amount, bool wasPayment = false}) {
    if (entryId != null) { _title.text = title!; _amt.text = amount!; } else { _title.clear(); _amt.clear(); }

    showModalBottomSheet(context: context, isScrollControlled: true, shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(25))), builder: (c) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom, left: 20, right: 20, top: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(entryId == null ? "নতুন এন্ট্রি যোগ করুন" : "এন্ট্রি আপডেট করুন", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.orange[900])),
          SizedBox(height: 15),
          TextField(controller: _title, decoration: InputDecoration(labelText: "বিবরণ (বাংলায় বলুন)", border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)), suffixIcon: IconButton(icon: Icon(Icons.mic, color: Colors.orange), onPressed: _listenVoice))),
          SizedBox(height: 15),
          TextField(controller: _amt, decoration: InputDecoration(labelText: "টাকার পরিমাণ", border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))), keyboardType: TextInputType.number),
          SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _addOrUpdateEntry(entryId: entryId, oldType: wasPayment, oldAmount: double.tryParse(amount ?? "0"), isBill: false),
                  icon: Icon(Icons.add_circle), label: Text("পণ্য কেনা"),
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.white, padding: EdgeInsets.symmetric(vertical: 15), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _addOrUpdateEntry(entryId: entryId, oldType: wasPayment, oldAmount: double.tryParse(amount ?? "0"), isBill: true),
                  icon: Icon(Icons.remove_circle), label: Text("বিল দেওয়া"),
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white, padding: EdgeInsets.symmetric(vertical: 15), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                ),
              ),
            ],
          ),
          SizedBox(height: 25),
        ],
      ),
    ));
  }
}