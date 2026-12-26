import Foundation

@main struct PanelMatchCheck {
    static var passed=0
    static func check(_ result:Bool,_ message:String) {
        guard result else { fatalError(message) }
        passed+=1
    }
    static func id(_ pid:Int32,_ number:UInt32,_ date:Double)->PanelID {
        PanelID(owner:pid,number:number,launched:Date(timeIntervalSince1970:date))
    }
    static let desk=CGRect(x:0,y:33,width:1512,height:879)
    static let frame=CGRect(x:678,y:-714,width:1138,height:1867)
    static func row(_ id:PanelID,_ f:CGRect=frame,_ layer:Int=6)->WindowRow {
        WindowRow(key:id,frame:f,layer:layer,elevated:layer>0)
    }
    static func propertyRoundTrip(_ dict:[String:Any]) throws -> PinRecord? {
        let bytes=try PropertyListSerialization.data(fromPropertyList:["pinnedPanel":dict],format:.binary,options:0)
        return try decode(bytes)
    }
    static func decode(_ data:Data) throws -> PinRecord? {
        let root=try PropertyListSerialization.propertyList(from:data,options:[],format:nil) as? [String:Any]
        guard let p=root?["pinnedPanel"] as? [String:Any] else { return nil }
        return PinRecord(saved:p)
    }
    static func simulate(_ saved:PinRecord, replacement:WindowRow, original:Observation = .gone) throws -> PinRecord {
        var search=PanelSearch()
        let candidate=MatchResult.find(saved,in:[replacement],screens:[desk],original:original)
        check(search.consider(candidate,record:saved,trusted:true,now:0)==nil,"binding must not be immediate")
        check(search.consider(candidate,record:saved,trusted:true,now:0.1)==nil,"too early")
        guard let ticket=search.consider(candidate,record:saved,trusted:true,now:1.8) else { fatalError("no ticket") }
        check(search.consider(candidate,record:saved,trusted:true,now:2)==nil,"duplicate AX request")
        guard let updated=search.finish(ticket,record:saved,latest:candidate,movable:true,subrole:"AXFloatingWindow",now:2),
              let dict=updated.dictionary(),let loaded=try propertyRoundTrip(dict) else { fatalError("no association") }
        check(!search.current(ticket),"one shot only")
        check(updated.id==replacement.key && loaded.id==updated.id,"new key")
        check(loaded.automatic==(saved.automatic || saved.id != replacement.key),"automatic flag")
        check(loaded.layer==replacement.layer && loaded.subrole=="AXFloatingWindow","remember layer and role")
        check(loaded.anchor?.size==saved.anchor?.size && loaded.anchor?.offset==saved.anchor?.offset,"calibration retained")
        check(search.status == (updated.automatic ? .reconnected : .verified),"status")
        return loaded
    }
    static func main() throws {
        let old=id(10,20,100), next=id(11,51,200), other=id(11,52,200)
        let anchor=Anchor(point:CGPoint(x:1400,y:240),panel:frame)!
        let legacy:[String:Any]=["owner":10,"id":20,"launch":old.launched,"cornerAnchor":try JSONEncoder().encode(anchor)]
        let saved=try propertyRoundTrip(legacy)!
        check(saved.layer==nil && saved.anchor != nil && !saved.automatic,"3.0.4 migration")
        let learned=try simulate(saved,replacement:row(old),original:.frame(frame))
        let shifted=frame.offsetBy(dx:-440,dy:200)
        let fresh=try simulate(learned,replacement:row(next,shifted))
        let pet=fresh.anchor!.footprint(in:shifted)!
        check(pet.midX==960 && pet.midY==440,"relative position follows new origin")
        let trip=MovePlan.make(box:FloatBox(key:fresh.id,frame:shifted),pet:pet,screens:[desk])!
        check(trip.home==shifted && trip.key==next && trip.key != saved.id,"return to new session's position")
        check(trip.petAt(trip.corner).origin==CGPoint(x:20,y:53),"corner from new position")
        _=try simulate(fresh,replacement:row(other)) // panel rebuilt without relaunch
        let migration=saved.upgrading(from:row(old))!
        check(migration.layer==6 && migration.id==old,"capture layer before AX permission")
        check(saved.upgrading(from:row(next))==nil,"stale ID cannot teach layer")
        check(saved.upgrading(from:row(old,frame,0))==nil,"ordinary window cannot teach layer")
        _=try simulate(migration,replacement:row(next))
        _=try simulate(learned,replacement:row(id(10,20,201))) // PID and window number reused

        func query(_ rows:[WindowRow],_ pin:PinRecord=learned,_ original:Observation = .gone,
                   _ screens:[CGRect]=[desk])->MatchResult {
            MatchResult.find(pin,in:rows,screens:screens,original:original)
        }
        func expect(_ result:MatchResult,_ status:MatchStatus) {
            guard case .wait(let s)=result else { fatalError("unexpected match: \(status)") }
            check(s==status,"\(status) != \(s)")
        }
        expect(query([]),.waiting)
        expect(query([row(next)],saved),.legacy)
        expect(query([row(next,frame,0)]),.waiting)
        expect(query([row(next,frame,5)]),.incompatible)
        expect(query([row(next,frame.offsetBy(dx:2600,dy:0))]),.incompatible)
        expect(query([row(next,frame.insetBy(dx:4,dy:2))]),.incompatible)
        expect(query([row(next)],learned,.unavailable),.hidden)
        expect(query([row(next)],learned,.frame(frame)),.incompatible)
        if case .unique(let manual)=query([row(old),row(next,shifted)],learned,.frame(frame)) {
            check(manual.key==old,"existing manual anchor still protected")
        } else { fatalError("manual match missing") }
        expect(query([row(next,shifted),row(other)],fresh,.frame(shifted)),.ambiguous)
        expect(query([row(next)],learned,.gone,[]),.incompatible)
        expect(query([row(next)],learned,.gone,[desk,desk]),.incompatible)
        let duplicate=query([row(next),row(other,shifted)])
        expect(duplicate,.ambiguous)
        expect(query([row(next),row(other,shifted,7)]),.ambiguous)
        let oldImage=try propertyRoundTrip(legacy.filter{$0.key != "cornerAnchor"})!
        expect(query([row(next)],oldImage),.uncalibrated)
        var bad=legacy
        bad["cornerAnchor"]=Data([0,2,3])
        let corrupt=try propertyRoundTrip(bad)
        check(corrupt==nil,"corrupt profile")
        bad=legacy;bad["owner"] = -10
        check(PinRecord(saved:bad)==nil,"invalid pid")
        bad=legacy;bad["automatic"]=true
        check(PinRecord(saved:bad)==nil,"incomplete automatic profile")
        let single=query([row(next),row(other,frame,0)])
        var search=PanelSearch()
        check(search.consider(single,record:learned,trusted:false,now:0)==nil && search.status == .needsAccess,"no AX permission")
        _=search.consider(single,record:learned,trusted:true,now:1)
        check(search.consider(query([row(next,shifted)]),record:learned,trusted:true,now:2)==nil,"moving window")
        check(search.consider(single,record:learned,trusted:true,now:3)==nil,"moved back")
        let stale=search.consider(single,record:learned,trusted:true,now:4)!
        search.reset(.manual)
        check(search.finish(stale,record:learned,latest:single,movable:true,subrole:"AXFloatingWindow",now:4)==nil,"manual selection beats stale callback")
        func start() -> PanelSearch.Ticket {
            search.reset(.waiting)
            _=search.consider(single,record:learned,trusted:true,now:0)
            return search.consider(single,record:learned,trusted:true,now:1)!
        }
        for changed in [duplicate,query([row(other)]),query([row(next,shifted)]),query([])] {
            let t=start()
            check(search.finish(t,record:learned,latest:changed,movable:true,subrole:"AXFloatingWindow",now:2)==nil,"changed while resolving")
        }
        let wrong=start()
        check(search.finish(wrong,record:learned,latest:single,movable:true,subrole:"AXDialog",now:2)==nil,"wrong role")
        let rejected=start()
        check(search.finish(rejected,record:learned,latest:single,movable:false,subrole:"AXFloatingWindow",now:2)==nil,"not movable")
        check(search.consider(single,record:learned,trusted:true,now:2.5)==nil,"cooldown")
        let retry=search.consider(single,record:learned,trusted:true,now:5)!
        check(search.finish(retry,record:learned,latest:single,movable:true,subrole:"AXFloatingWindow",now:5)?.id==next,"automatic retry")
        if CommandLine.arguments.count==2 {
            let data=try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1]))
            guard let real=try decode(data), let calibration=real.anchor else { fatalError("no saved calibration") }
            let testFrame=CGRect(origin:CGPoint(x:600-calibration.offset.x,y:300-calibration.offset.y),size:calibration.size)
            let prepared=real.upgrading(from:row(real.id,testFrame)) ?? real
            let match=MatchResult.find(prepared,in:[row(next,testFrame,prepared.layer ?? 6)],screens:[desk],original:.gone)
            if case .unique(let found)=match { check(found.key==next,"real calibration") } else { fatalError("saved anchor") }
            check(calibration.footprint(in:testFrame)?.origin==CGPoint(x:548,y:248),"new position")
            print("Saved calibration decoded; synthetic window lookup passed. No preference writes.")
        }
        print("PanelMatchCheck passed \(passed) assertions")
    }
}
