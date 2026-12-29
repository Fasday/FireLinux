program ResourceLeakChecks;

uses
  System.StartUpCopy, System.SysUtils, System.Classes, System.Types, System.UITypes,
  Posix.Dirent, Posix.Time, FMX.Forms, FMX.Types, FMX.Graphics, FireLinux.Backend,
  FireLinux.Wayland.Platform, FireLinux.Posix, CheckSupport,
  DUnitX.TestFramework, CheckRunner;

type
  [TestFixture]
  TResourcesTests = class
  public
    [Test]
    procedure WindowCycles;
  end;

  [TestFixture]
  TEventLoopTests = class
  public
    [Test]
    procedure LoadAndIdle;
  end;

  TLoad = class
    Forms: array[0..31] of TForm;
    Ticks, MaxGap, Phase: Integer;
    Start, Previous, IdleStart, CPUStart: Int64;
    procedure Tick(Sender: TObject);
    procedure Run;
  end;

function CPUTime: Int64;
var
  T: timespec;
begin
  Assert.IsTrue(clock_gettime(CLOCK_PROCESS_CPUTIME_ID, @T) = 0, 'Cannot measure CPU time');
  Result := Int64(T.tv_sec) * 1000000 + T.tv_nsec div 1000;
end;

procedure TLoad.Tick(Sender: TObject);
begin
  var Now := MonotonicMs;
  case Phase of
    0:
      begin
        Inc(Ticks);
        if Now - Previous > MaxGap then
          MaxGap := Now - Previous;
        Previous := Now;
        for var Form in Forms do
          Form.Invalidate;
        if Now - Start < 1200 then
          Exit;
        System.Writeln('32 windows, 20 ms timer: ticks=', Ticks, ', max gap ms=', MaxGap);
        Assert.IsTrue((Ticks >= 15) and (MaxGap < 700), 'Starved timer during rendering');
        for var I := 1 to High(Forms) do
          FreeAndNil(Forms[I]);
        Phase := 1;
        TTimer(Sender).Interval := 300;
      end;
    1:
      begin
        // Measure the real event loop after the last close/paint events drain.
        Phase := 2;
        TTimer(Sender).Interval := 1500;
        IdleStart := MonotonicMs;
        CPUStart := CPUTime;
      end;
    2:
      begin
        var Used := CPUTime - CPUStart;
        var Elapsed := Now - IdleStart;
        System.Writeln('Idle CPU us=', Used, ', elapsed ms=', Elapsed);
        Assert.IsTrue((Elapsed >= 1400) and (Used < Elapsed * 300), 'Busy idle loop or early timer');
        Phase := 3;
        Application.Terminate;
      end;
  end;
end;

procedure TLoad.Run;
begin
  var Timer := TTimer.Create(nil);
  try
    Timer.Enabled := False;
    for var I := 0 to High(Forms) do
    begin
      Forms[I] := TForm.CreateNew(nil);
      Forms[I].SetBounds(20 + (I mod 8) * 165, 20 + (I div 8) * 155, 150, 130);
      Forms[I].Show;
    end;
    Pump(400);
    for var Form in Forms do
      Assert.IsTrue(Form.Visible, 'Missing load window');
    Start := MonotonicMs;
    Previous := Start;
    Timer.Interval := 20;
    Timer.OnTimer := Tick;
    Timer.Enabled := True;
    Application.Run;
    Assert.IsTrue(Phase = 3, 'Event loop exited before idle measurement');
  finally
    Timer.Free;
    for var Form in Forms do
      Form.Free;
  end;
end;

function CountFds: Integer;
begin
  var Dir := opendir('/proc/self/fd');
  Assert.IsTrue(Dir <> nil, 'Cannot inspect file descriptors');
  Result := 0;
  try
    while True do
    begin
      var Entry := readdir(Dir);
      if Entry = nil then
        Break;
      if Ord(Entry^.d_name[0]) <> Ord('.') then
        Inc(Result);
    end;
  finally
    closedir(Dir);
  end;
end;

function ResidentKiB: Int64;
var
  F: TextFile;
  Line: string;
begin
  AssignFile(F, '/proc/self/status');
  Reset(F);
  try
    while not Eof(F) do
    begin
      Readln(F, Line);
      if Line.StartsWith('VmRSS:') then
        Exit(StrToInt64(Line.Substring(6).Replace('kB', '').Trim));
    end;
    raise Exception.Create('No VmRSS in /proc/self/status');
  finally
    CloseFile(F);
  end;
end;

procedure Cycle(Count: Integer);
begin
  for var I := 1 to Count do
  begin
    var Form := TForm.CreateNew(nil);
    try
      Form.SetBounds(10, 10, 160, 100);
      Form.Show;
      Application.ProcessMessages;
      Form.Hide;
      Form.Show;
      if Driver.IsWayland then
        WaitFor(function: Boolean begin Result := WlDisplay.Windows.Last.Mapped end, 'mapped stress window')
      else
        Application.ProcessMessages;
    finally
      Form.Free;
    end;
    Application.ProcessMessages;
  end;
  Pump(100);
end;

procedure TResourcesTests.WindowCycles;
begin
  var Count := StrToIntDef(ParamStr(1), 1000);
  Assert.IsTrue(Count > 0, 'Invalid cycle count');
  var Forms := Screen.FormCount;
  Cycle(30);
  var Windows: Integer;
  if Driver.IsWayland then
    Windows := WlDisplay.Windows.Count
  else
    Windows := XWindowCount(False);
  var Fds := CountFds;
  var Rss := ResidentKiB;
  var Done := 0;
  while Done < Count do
  begin
    var Batch := Count - Done;
    if Batch > 100 then
      Batch := 100;
    Cycle(Batch);
    Inc(Done, Batch);
    var Delta := ResidentKiB - Rss;
    System.Writeln(Done, ' cycles, fds=', CountFds, ', RSS delta KiB=', Delta);
    Assert.IsTrue(Screen.FormCount = Forms, 'Retained FMX forms');
    if Driver.IsWayland then
      Assert.IsTrue(WlDisplay.Windows.Count = Windows, 'Retained Wayland windows')
    else
      Assert.IsTrue(XWindowCount(False) = Windows, 'Retained X11 windows');
    Assert.IsTrue(CountFds <= Fds + 1, 'File descriptor growth');
    // Allow allocator arenas and driver caches, but not a retained frame per cycle.
    Assert.IsTrue(Delta < 32 * 1024, 'Resident memory growth above 32 MiB');
  end;
  Assert.AreEqual(Count, Done, 'Completed window cycles');
end;

procedure TEventLoopTests.LoadAndIdle;
begin
  var Load := TLoad.Create;
  try
    Load.Run;
  finally
    Load.Free;
  end;
end;

begin
  StartChecks;
  RequirePrivateDisplay;
  if ParamStr(1) = '--load' then
    RunFixture(TEventLoopTests)
  else
    RunFixture(TResourcesTests);
end.
