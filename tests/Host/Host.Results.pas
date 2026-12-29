unit Host.Results;

interface

uses
  System.SysUtils, System.JSON, Xml.XMLIntf;

type
  TResults = class
  private
    FLogs: string;
    FSummary: TJSONArray;
    FDocument: IXMLDocument;
    FRoot: IXMLNode;
    FPassed, FFailed, FSkipped: Integer;
    procedure Import(const Suite: IXMLNode; const FileName: string);
    procedure Totals(const Node: IXMLNode; TestCount, Failures, Errors, Skipped: Integer);
  public
    constructor Create(const Logs: string);
    destructor Destroy; override;
    procedure RecordResult(const Name, Status, Detail: string; DurationMs: Int64 = 0;
      const Reports: string = ''; ExpectCases: Boolean = False);
    function Finish: Integer;
  end;

implementation

uses
  System.IOUtils, System.Variants, System.RegularExpressions, Xml.XMLDoc, Xml.omnixmldom,
  Host.Process;

constructor TResults.Create(const Logs: string);
begin
  inherited Create;
  FLogs := Logs;
  FSummary := TJSONArray.Create;
  FDocument := NewXMLDocument;
  FDocument.Encoding := 'UTF-8';
  FDocument.Options := FDocument.Options - [doNodeAutoIndent];
  FRoot := FDocument.AddChild('testsuites');
  FRoot.Attributes['name'] := 'FireLinux';
end;

destructor TResults.Destroy;
begin
  FSummary.Free;
  inherited;
end;

procedure TResults.Import(const Suite: IXMLNode; const FileName: string);
begin
  var Doc := LoadXMLData(ReadText(FileName));
  var Root := Doc.DocumentElement;
  Require((Root <> nil) and (Root.NodeName = 'testsuites'), 'Invalid DUnitX report: ' + FileName);
  var Prefix := TPath.GetFileNameWithoutExtension(FileName);
  if Prefix = 'result' then
    Prefix := ''
  else
    Prefix := Prefix + '.';
  var Count := 0;
  for var I := 0 to Root.ChildNodes.Count - 1 do
  begin
    var Group := Root.ChildNodes[I];
    if Group.NodeName <> 'testsuite' then
      Continue;
    for var J := 0 to Group.ChildNodes.Count - 1 do
    begin
      var Source := Group.ChildNodes[J];
      if Source.NodeName <> 'testcase' then
        Continue;
      var Name := VarToStr(Source.Attributes['name']);
      var Fixture := VarToStr(Source.Attributes['classname']);
      Require((Name <> '') and (Fixture <> ''), 'Unnamed test in ' + FileName);
      var Test := Suite.AddChild('testcase');
      Test.Attributes['name'] := Prefix + Name;
      Test.Attributes['classname'] := VarToStr(Suite.Attributes['name']) + '.' + Fixture;
      Test.Attributes['time'] := Source.Attributes['time'];
      for var K := 0 to Source.ChildNodes.Count - 1 do
      begin
        var Child := Source.ChildNodes[K];
        if Child.NodeType <> ntElement then
          Continue;
        var Target := Test.AddChild(Child.NodeName);
        if Child.HasAttribute('message') then
          Target.Attributes['message'] := Child.Attributes['message'];
        Target.Text := Child.Text;
      end;
      Inc(Count);
    end;
  end;
  Require((Count > 0) and (Count = StrToIntDef(VarToStr(Root.Attributes['tests']), -1)),
    'Empty or incomplete DUnitX report: ' + FileName);
end;

procedure TResults.Totals(const Node: IXMLNode; TestCount, Failures, Errors, Skipped: Integer);
begin
  Node.Attributes['tests'] := TestCount;
  Node.Attributes['failures'] := Failures;
  Node.Attributes['errors'] := Errors;
  Node.Attributes['skipped'] := Skipped;
end;

procedure TResults.RecordResult(const Name, Status, Detail: string; DurationMs: Int64;
  const Reports: string; ExpectCases: Boolean);
begin
  var Suite := FRoot.AddChild('testsuite');
  Suite.Attributes['name'] := Name;
  var Seconds := FormatFloat('0.000', DurationMs / 1000, TFormatSettings.Invariant);
  Suite.Attributes['time'] := Seconds;
  var State := Status;
  var Reason := Detail;
  if (Reports <> '') and DirectoryExists(Reports) then
  try
    for var Path in TDirectory.GetFiles(Reports, '*.xml') do
      Import(Suite, Path);
  except
    on E: Exception do
    begin
      State := 'FAIL';
      Reason := (Reason + ' ' + E.Message).Trim;
    end;
  end;
  var Failures := 0;
  var Errors := 0;
  var Skipped := 0;
  for var I := 0 to Suite.ChildNodes.Count - 1 do
  begin
    var Children := Suite.ChildNodes[I].ChildNodes;
    if Children.FindNode('failure') <> nil then
      Inc(Failures);
    if Children.FindNode('error') <> nil then
      Inc(Errors);
    if Children.FindNode('skipped') <> nil then
      Inc(Skipped);
  end;
  if (State = 'PASS') and ((ExpectCases and (Suite.ChildNodes.Count = 0)) or (Failures + Errors + Skipped > 0)) then
  begin
    State := 'FAIL';
    Reason := 'Missing or unsuccessful DUnitX tests';
  end;
  // Host checks and failures before the DUnitX logger ran still need a result in CI.
  if (Suite.ChildNodes.Count = 0) or ((State = 'FAIL') and (Failures + Errors = 0)) then
  begin
    var Test := Suite.AddChild('testcase');
    Test.Attributes['classname'] := 'FireLinux.Host';
    Test.Attributes['name'] := Name;
    Test.Attributes['time'] := Seconds;
    if State = 'FAIL' then
    begin
      Test.AddChild('error').Attributes['message'] := TRegEx.Replace(Reason, '[\x00-\x08\x0b\x0c\x0e-\x1f]', '');
      Inc(Errors);
    end
    else if State = 'SKIP' then
    begin
      Test.AddChild('skipped').Attributes['message'] := Reason;
      Inc(Skipped);
    end;
  end;
  Totals(Suite, Suite.ChildNodes.Count, Failures, Errors, Skipped);
  if State = 'FAIL' then
    Inc(FFailed)
  else if State = 'SKIP' then
    Inc(FSkipped)
  else
    Inc(FPassed);
  Writeln(State, ' ', Name, ' ', Reason);
  Flush(Output);
  FSummary.AddElement(TJSONObject.Create.AddPair('name', Name).AddPair('status', State)
    .AddPair('seconds', TJSONNumber.Create(Seconds)).AddPair('detail', Reason));
  WriteText(FLogs + 'summary.json', FSummary.Format + sLineBreak);
end;

function TResults.Finish: Integer;
begin
  if FSummary.Count = 0 then
    RecordResult('selection', 'FAIL', 'No matching test cases');
  var Tests := 0;
  var Errors := 0;
  var Failures := 0;
  var Skipped := 0;
  for var I := 0 to FRoot.ChildNodes.Count - 1 do
  begin
    var Suite := FRoot.ChildNodes[I];
    if Suite.NodeName <> 'testsuite' then
      Continue;
    Inc(Tests, Integer(Suite.Attributes['tests']));
    Inc(Errors, Integer(Suite.Attributes['errors']));
    Inc(Failures, Integer(Suite.Attributes['failures']));
    Inc(Skipped, Integer(Suite.Attributes['skipped']));
  end;
  Totals(FRoot, Tests, Failures, Errors, Skipped);
  FDocument.SaveToFile(FLogs + 'junit.xml');
  Writeln('JUnit: ', Tests, ' tests, ', Failures, ' failures, ', Errors, ' errors, ', Skipped, ' skipped');
  Writeln('Scenarios: ', FPassed, ' passed, ', FFailed, ' failed, ', FSkipped, ' skipped. ', FLogs);
  Result := Ord((FFailed > 0) or (FPassed = 0));
end;

end.
