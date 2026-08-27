{ ============================================================================
  CreateSignalBenchNetClasses.pas

  Creates the 9 SignalBench PCB net classes and populates their members.

  WHY THIS EXISTS
    A .RUL file carries design RULES only. Altium has no import format for net
    CLASSES. Every rule scoped to InNetClass('GND') / InNetClass('USB_HS') etc.
    governs NOTHING until the class it names actually exists.
    This is not theoretical: the live board has a rule Width_Power scoped to
    InNetClass('Power') -- a class that does not exist -- and it has therefore
    been governing nothing.

    >>> RUN THIS BEFORE IMPORTING SignalBench_proposed.RUL <<<

  HOW TO RUN
    1. Open SignalBench.PcbDoc and make it the ACTIVE document.
    2. DXP >> Run Script...  (or File >> Run Script)
    3. Choose CreateSignalBenchNetClasses.
    4. Read the report it opens. Any net listed as MISSING was NOT added.

  IDEMPOTENT
    Re-running is safe. If a class already exists its membership is cleared and
    rebuilt rather than duplicated. No existing class of another name is touched.

  SAFETY
    Nets are validated against the board before being added. A net name that
    does not exist is reported, never silently skipped -- this is the guard
    against the KiCad/Altium naming drift (+5V vs +5VD) and against the
    trailing-space net twin this project has a documented history of.

  API basis: Altium PCB scripting -- PCBServer.PCBClassFactoryByClassMember /
  IPCB_ObjectClass (AddMemberByName, RemoveAllMembers, SuperClass, Name).
  ============================================================================ }

Const
    ClassCount = 9;

Var
    Board      : IPCB_Board;
    BoardNets  : TStringList;
    Report     : TStringList;
    Defs       : TStringList;


{ Collect every net name on the board. Dummy param hides it from the runner. }
Procedure LoadBoardNets(Dummy : Integer);
Var
    It  : IPCB_BoardIterator;
    Net : IPCB_Net;
Begin
    BoardNets := TStringList.Create;
    BoardNets.Sorted     := True;
    BoardNets.Duplicates := dupIgnore;

    It := Board.BoardIterator_Create;
    It.AddFilter_ObjectSet(MkSet(eNetObject));
    It.AddFilter_LayerSet(AllLayers);
    It.AddFilter_Method(eProcessAll);

    Net := It.FirstPCBObject;
    While Net <> Nil Do
    Begin
        BoardNets.Add(Net.Name);
        Net := It.NextPCBObject;
    End;
    Board.BoardIterator_Destroy(It);
End;


{ Find an existing net class by name, or Nil. }
Function FindNetClass(AName : String) : IPCB_ObjectClass;
Var
    It : IPCB_BoardIterator;
    Cl : IPCB_ObjectClass;
Begin
    Result := Nil;
    It := Board.BoardIterator_Create;
    It.AddFilter_ObjectSet(MkSet(eClassObject));
    It.AddFilter_LayerSet(AllLayers);
    It.AddFilter_Method(eProcessAll);

    Cl := It.FirstPCBObject;
    While Cl <> Nil Do
    Begin
        If (Cl.MemberKind = eClassMemberKind_Net) And (Cl.Name = AName) Then
        Begin
            Result := Cl;
            Break;
        End;
        Cl := It.NextPCBObject;
    End;
    Board.BoardIterator_Destroy(It);
End;


{ Build one class and add its members. MemberCSV is comma separated. }
Procedure BuildClass(AName : String; MemberCSV : String);
Var
    Cl       : IPCB_ObjectClass;
    Members  : TStringList;
    i        : Integer;
    NetName  : String;
    Added    : Integer;
    Missing  : String;
    Existing : Boolean;
    Rest     : String;
    C        : Integer;
Begin
    Members := TStringList.Create;
    Rest := MemberCSV;
    While Rest <> '' Do
    Begin
        C := Pos(',', Rest);
        If C > 0 Then
        Begin
            Members.Add(Copy(Rest, 1, C - 1));
            Rest := Copy(Rest, C + 1, Length(Rest) - C);
        End
        Else
        Begin
            Members.Add(Rest);
            Rest := '';
        End;
    End;

    Cl := FindNetClass(AName);
    Existing := (Cl <> Nil);

    If Not Existing Then
    Begin
        Cl := PCBServer.PCBClassFactoryByClassMember(eClassMemberKind_Net);
        Cl.SuperClass := False;
        Cl.Name       := AName;
        Board.AddPCBObject(Cl);
    End
    Else
        Cl.RemoveAllMembers;   { rebuild membership rather than duplicate }

    Added   := 0;
    Missing := '';

    For i := 0 To Members.Count - 1 Do
    Begin
        NetName := Trim(Members[i]);
        If NetName = '' Then Continue;

        If BoardNets.IndexOf(NetName) >= 0 Then
        Begin
            Cl.AddMemberByName(NetName);
            Added := Added + 1;
        End
        Else
            Missing := Missing + NetName + ' ';
    End;

    If Existing Then
        Report.Add('  [UPDATED] ' + AName + ' -- ' + IntToStr(Added) + ' member(s)')
    Else
        Report.Add('  [CREATED] ' + AName + ' -- ' + IntToStr(Added) + ' member(s)');

    If Missing <> '' Then
        Report.Add('      !! MISSING (net not on board, NOT added): ' + Missing);

    Members.Free;
End;


Procedure CreateSignalBenchNetClasses;
Var
    i      : Integer;
    Line   : String;
    P      : Integer;
    OutFile: String;
Begin
    ShowMessage('CreateSignalBenchNetClasses: starting.');

    Board := PCBServer.GetCurrentPCBBoard;
    If Board = Nil Then
    Begin
        ShowMessage('No PCB document is active. Open SignalBench.PcbDoc first.');
        Exit;
    End;

    Report := TStringList.Create;
    Report.Add('SignalBench -- net class creation');
    Report.Add('Board: ' + Board.FileName);
    Report.Add('');

    LoadBoardNets(0);
    Report.Add('Nets found on board: ' + IntToStr(BoardNets.Count));
    Report.Add('');

    { ---- class definitions:  NAME=net,net,net ---------------------------- }
    Defs := TStringList.Create;
    Defs.Add('GND=GND');
    Defs.Add('PWR_3V3=+3V3');
    Defs.Add('PWR_HEAVY=USB5V,SysPwr,SYS_SW,VBAT');
    Defs.Add('PWR_MED=+1V2,+5V');
    Defs.Add('PWR_LOW=+2V5,V_PLL,V_PHY,FT_VCORE');
    Defs.Add('SWITCH=NetL1_1,NetL1_2,NetL2_1,NetL2_2,BL_SW');
    Defs.Add('USB_HS=USB_P,USB_M');
    Defs.Add('KELVIN=NetC11_2');
    Defs.Add('Default=');

    PCBServer.PreProcess;
    Try
        For i := 0 To Defs.Count - 1 Do
        Begin
            Line := Defs[i];
            P := Pos('=', Line);
            If P > 0 Then
                BuildClass(Copy(Line, 1, P - 1), Copy(Line, P + 1, Length(Line) - P));
        End;
    Finally
        PCBServer.PostProcess;
    End;

    Report.Add('');
    Report.Add('NOTE: "Default" is created empty on purpose -- in Altium every net');
    Report.Add('not in another class is already covered by the All-scope rules, so');
    Report.Add('Default needs no explicit membership.');
    Report.Add('');
    Report.Add('NEXT STEP: now import SignalBench_proposed.RUL');
    Report.Add('(Design >> Rules >> Import). Rules imported BEFORE these classes');
    Report.Add('exist would have landed inert.');

    Board.ViewManager_FullUpdate;
    Board.GraphicallyInvalidate;

    { Always show it first -- a failed SaveToFile or a no-op OpenDocument must not
      be able to swallow the result. File save is best-effort after the fact. }
    ShowMessage(Report.Text);

    OutFile := 'C:\AltiumGen\NetClassReport.txt';
    Try
        Report.SaveToFile(OutFile);
    Except
    End;

    Defs.Free;
    BoardNets.Free;
    Report.Free;
End;
