program WindowLifecycleChecks;

uses
  System.StartUpCopy, System.SysUtils, System.Classes, System.Types, System.UITypes,
  System.Diagnostics, FMX.Types, FMX.Forms, FMX.Graphics, FMX.Platform,
  FMX.Platform.Linux, FireLinux.Api, FireLinux.Backend, CheckSupport,
  DUnitX.TestFramework, CheckRunner;

type
  TProbe = class(TForm)
  public
    class var Destroyed: Integer;
    destructor Destroy; override;
  end;

  TEvents = class
    Action: TCloseAction;
    Veto, CloseOnPaint, HideOnResize: Boolean;
    Paints, Closes, Ticks, Stage: Integer;
    Outer, Inner: TForm;
    Timer: TTimer;
    LastDown: TObject;
    procedure MouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Single);
    procedure Query(Sender: TObject; var Allow: Boolean);
    procedure Close(Sender: TObject; var Value: TCloseAction);
    procedure Paint(Sender: TObject; Canvas: TCanvas; const Dirty: TRectF);
    procedure Resize(Sender: TObject);
    procedure ModalTick(Sender: TObject);
    procedure RemoveTimer(Sender: TObject);
  end;

  [TestFixture]
  TLifecycleTests = class
  private
    Events: TEvents;
    Owner: TComponent;
  public
    [Setup]
    procedure SetUp;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure CloseActions;
    [Test]
    procedure NestedModals;
    [Test]
    procedure SelfRemovingTimer;
    [Test]
    procedure ThreadDispatch;
    [Test]
    procedure ReplaceFromCallback;
  end;

  [TestFixture]
  TStackingTests = class
  public
    [Test]
    procedure CaptureAndOwnerLifetime;
  end;

destructor TProbe.Destroy;
begin
  Inc(Destroyed);
  inherited;
end;

procedure TEvents.Query(Sender: TObject; var Allow: Boolean);
begin
  Allow := not Veto;
end;

procedure TEvents.MouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Single);
begin
  LastDown := Sender;
end;

procedure TEvents.Close(Sender: TObject; var Value: TCloseAction);
begin
  Inc(Closes);
  Value := Action;
end;

procedure TEvents.Paint(Sender: TObject; Canvas: TCanvas; const Dirty: TRectF);
begin
  Inc(Paints);
  if CloseOnPaint then
  begin
    CloseOnPaint := False;
    TForm(Sender).Close;
  end;
end;

procedure TEvents.Resize(Sender: TObject);
begin
  if HideOnResize then
  begin
    HideOnResize := False;
    TForm(Sender).Hide;
  end;
end;

procedure TEvents.ModalTick(Sender: TObject);
begin
  case Stage of
    0:
      begin
        Stage := 1;
        Assert.IsTrue(Outer.Visible, 'Outer dialog visible');
        Assert.IsTrue(Inner.ShowModal = mrYes, 'Nested modal result');
        Assert.IsTrue(not Inner.Visible and Outer.Visible and (Stage = 2), 'Outer loop resumed');
        Stage := 3;
        Outer.ModalResult := mrRetry;
      end;
    1:
      begin
        Assert.IsTrue(Inner.Visible, 'Nested dialog visible');
        Stage := 2;
        Inner.ModalResult := mrYes;
      end;
  end;
end;

procedure TEvents.RemoveTimer(Sender: TObject);
begin
  Inc(Ticks);
  FreeAndNil(Timer);
end;

procedure TLifecycleTests.CloseActions;
begin
  TProbe.Destroyed := 0;
  var Baseline := Screen.FormCount;
  var Form := TProbe.CreateNew(Owner);
  Form.OnCloseQuery := Events.Query;
  Form.OnClose := Events.Close;
  Form.OnPaint := Events.Paint;
  Form.OnResize := Events.Resize;
  Form.Show;
  WaitFor(function: Boolean begin Result := Events.Paints > 0 end, 'first paint');
  var Handle := Form.Handle;
  Events.Veto := True;
  Form.Close;
  Assert.IsTrue(Form.Visible and (Events.Closes = 0), 'CloseQuery veto');
  Events.Veto := False;
  Events.Action := TCloseAction.caNone;
  Form.Close;
  Assert.IsTrue(Form.Visible and (Events.Closes = 1), 'caNone');
  Events.Action := TCloseAction.caHide;
  Form.Close;
  Assert.IsTrue(not Form.Visible and (Form.Handle = Handle) and (TProbe.Destroyed = 0), 'caHide');
  Events.Paints := 0;
  Form.Show;
  WaitFor(function: Boolean begin Result := Events.Paints > 0 end, 'first paint after caHide');
  Events.HideOnResize := True;
  Form.Width := Form.Width + 40;
  WaitFor(function: Boolean begin Result := not Form.Visible end, 'Hide from OnResize');
  Events.Action := TCloseAction.caFree;
  Events.CloseOnPaint := True;
  Form.Show;
  WaitFor(function: Boolean begin Result := TProbe.Destroyed = 1 end, 'caFree from OnPaint');
  Assert.IsTrue((Events.Closes = 3) and (Screen.FormCount = Baseline), 'Exactly one destruction and no stale forms');
end;

procedure TLifecycleTests.NestedModals;
begin
  Events.Outer := TForm.CreateNew(Owner);
  Events.Inner := TForm.CreateNew(Owner);
  Events.Timer := TTimer.Create(Owner);
  Events.Timer.Interval := 50;
  Events.Timer.OnTimer := Events.ModalTick;
  Events.Timer.Enabled := True;
  Assert.IsTrue(Events.Outer.ShowModal = mrRetry, 'Outer result');
  Assert.IsTrue((Events.Stage = 3) and not Events.Outer.Visible, 'Nested modal loops ended');
end;

procedure TLifecycleTests.SelfRemovingTimer;
begin
  Events.Timer := TTimer.Create(Owner);
  Events.Timer.Interval := 5;
  Events.Timer.OnTimer := Events.RemoveTimer;
  Events.Timer.Enabled := True;
  WaitFor(function: Boolean begin Result := Events.Timer = nil end, 'self-removing timer');
  Pump(50);
  Assert.IsTrue(Events.Ticks = 1, 'Deleted timer never fires again');
end;

procedure TLifecycleTests.ThreadDispatch;
begin
  var Sent := 0;
  var Queued := 0;
  var WrongThread := False;
  var Worker := TThread.CreateAnonymousThread(
    procedure
    begin
      for var I := 1 to 64 do
      begin
        TThread.Queue(nil,
          procedure
          begin
            WrongThread := WrongThread or (TThread.CurrentThread.ThreadID <> MainThreadID);
            Inc(Queued);
          end);
        TThread.Synchronize(nil,
          procedure
          begin
            WrongThread := WrongThread or (TThread.CurrentThread.ThreadID <> MainThreadID);
            Inc(Sent);
          end);
      end;
    end);
  Worker.FreeOnTerminate := False;
  try
    Worker.Start;
    WaitFor(function: Boolean begin Result := Worker.Finished end, 'worker completion', 8000);
    Worker.WaitFor;
    CheckSynchronize;
    Assert.IsTrue((Worker.FatalException = nil) and not WrongThread and (Sent = 64) and (Queued = 64), 'Main thread work lost');
  finally
    Worker.Free;
  end;
end;

var
  Victim, Replacement: Pointer;
  Replaced, Repainted: Integer;

procedure PaintReplacement(Data, Context: Pointer; const Dirty: TRectF);
begin
  Assert.IsTrue((Context <> nil) and not Dirty.IsEmpty, 'Replacement frame');
  Inc(Repainted);
end;

procedure ReplaceWindow;
begin
  Inc(Replaced);
  Assert.IsTrue(Victim <> nil, 'Callback for an already destroyed window');
  Driver.DestroyWindow(Victim);
  Victim := nil;
  if Replaced = 1 then
    Exit;
  var Info := Default(TWindowBinding);
  Info.Bounds := RectF(15, 15, 191, 131);
  Info.Paint := PaintReplacement;
  Replacement := Driver.CreateWindow(Info);
  Driver.ShowWindow(Replacement, True);
end;

procedure ReplaceOnPaint(Data, Context: Pointer; const Dirty: TRectF);
begin
  ReplaceWindow;
end;

procedure ReplaceOnState(Data: Pointer; State: TWindowState);
begin
  if State = TWindowState.wsMaximized then
    ReplaceWindow;
end;

procedure TLifecycleTests.ReplaceFromCallback;
begin
  Replaced := 0;
  for var I := 1 to 10 do
  begin
    var Info := Default(TWindowBinding);
    Info.Bounds := RectF(10, 10, 250, 140);
    if Odd(I) then
      Info.Paint := ReplaceOnPaint
    else
      Info.StateChanged := ReplaceOnState;
    Repainted := 0;
    Victim := Driver.CreateWindow(Info);
    try
      Driver.ShowWindow(Victim, True);
      if not Odd(I) then
        Driver.SetWindowState(Victim, TWindowState.wsMaximized);
      if I = 1 then
        WaitFor(function: Boolean begin Result := Victim = nil end, 'destroy from paint')
      else
        WaitFor(function: Boolean begin Result := Repainted > 0 end, 'replacement window paint');
      Assert.IsTrue((Replaced = I) and (Victim = nil), 'Stale window callback');
    finally
      if Victim <> nil then
        Driver.DestroyWindow(Victim);
      if Replacement <> nil then
        Driver.DestroyWindow(Replacement);
      Replacement := nil;
    end;
  end;
end;

procedure TestStack(Events: TEvents);
  function NewForm(Owner: TForm; const Title: string; Top: Boolean = False): TForm;
  begin
    Result := TProbe.CreateNew(Owner);
    Result.Caption := Title;
    if Top then
      Result.FormStyle := TFormStyle.StayOnTop;
    Result.BorderStyle := TFmxFormBorderStyle.None;
    Result.SetBounds(100, 100, 360, 240);
    Result.OnMouseDown := Events.MouseDown;
    Result.Show;
    Pump(150);
  end;

  procedure Click(Expected: TForm; const Reason: string);
  begin
    Pump(120);
    Events.LastDown := nil;
    var P := Expected.ClientToScreen(PointF(140, 80));
    Assert.IsTrue(FmuxGenMouseMove(P.X, P.Y) and FmuxGenMouseDown(1) and FmuxGenMouseUp(1), 'Generate pointer events');
    WaitFor(function: Boolean begin Result := Events.LastDown <> nil end, Reason);
    Assert.IsTrue(Events.LastDown = Expected, Reason + ': expected ' + Expected.Caption + ', received ' + TForm(Events.LastDown).Caption);
  end;

begin
  RequirePrivateDisplay;
  var Forms := Screen.FormCount;
  var Destroyed := TProbe.Destroyed;
  var First := NewForm(nil, 'Owner');
  try
    var Second := NewForm(First, 'Owned');
    Second.BringToFront;
    Click(Second, 'Second window at front');
    Second.SendToBack;
    Click(First, 'SendToBack');
    Second.BringToFront;
    Click(Second, 'BringToFront');
    Driver.SetCapture(FormToWnd(First));
    try
      Click(First, 'Capture over sibling');
    finally
      Driver.ReleaseCapture(FormToWnd(First));
    end;
    Second.BringToFront;
    Click(Second, 'Released capture');
    var Top := NewForm(First, 'Floating', True);
    First.BringToFront;
    Click(Top, 'StayOnTop above activated normal form');
    Top.Hide;
    First.BringToFront;
    Click(First, 'Hidden tool window does not intercept clicks');
    Top.Show;
    Click(Top, 'Remapped floating window');
    Events.Action := TCloseAction.caFree;
    First.OnClose := Events.Close;
    First.Close;
    First := nil;
    WaitFor(function: Boolean begin Result := TProbe.Destroyed = Destroyed + 3 end, 'Owner and two visible owned windows freed');
    Assert.IsTrue(Screen.FormCount = Forms, 'Owned forms remain in Screen');
  finally
    First.Free;
  end;
end;

// The WSLg host checks its own visible windows while the Linux process keeps the form alive.
procedure ObserveVisibility;
  procedure Report(const Stage: string);
  begin
    Pump(400);
    System.Writeln('stage ', Stage);
    Flush(Output);
    Readln;
  end;
begin
  var Form := TForm.CreateNew(nil);
  try
    Form.Caption := ParamStr(2);
    Form.SetBounds(100, 100, 410, 260);
    Form.Show;
    Report('shown');
    Form.Hide;
    Report('hidden');
    Form.Show;
    Report('reshown');
    Form.Close;
    Report('closed');
    for var I := 1 to 5 do
    begin
      Form.Show;
      Pump(100);
      Form.Hide;
    end;
    Form.Show;
    Report('cycled');
  finally
    Form.Free;
  end;
  Report('freed');
end;

procedure TLifecycleTests.SetUp;
begin
  Owner := TComponent.Create(nil);
  Events := TEvents.Create;
end;

procedure TLifecycleTests.TearDown;
begin
  Owner.Free;
  Events.Free;
end;

procedure TStackingTests.CaptureAndOwnerLifetime;
begin
  var Events := TEvents.Create;
  try
    TestStack(Events);
  finally
    Events.Free;
  end;
end;

begin
  StartChecks;
  if ParamStr(1) = '--observe' then
    ObserveVisibility
  else if ParamStr(1) = '--stack' then
    RunFixture(TStackingTests)
  else
    RunFixture(TLifecycleTests);
end.
