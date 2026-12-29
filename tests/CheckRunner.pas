unit CheckRunner;

interface

procedure RunFixture(Fixture: TClass);

implementation

uses System.SysUtils, DUnitX.TestFramework, DUnitX.Filters, DUnitX.Loggers.XML.JUnit;

procedure RunFixture(Fixture: TClass);
begin
  // The host chooses the scenario and owns the command line (file names, renderer, protocol mode).
  TDUnitX.RegisterTestFixture(Fixture);
  var Selected := GetEnvironmentVariable('FIRELINUX_DUNITX_TEST');
  if Selected <> '' then
    TDUnitX.Filter := TNameFilter.Create(Selected);
  var Runner := TDUnitX.CreateRunner;
  // Only run explicitly selected fixtures. Other modes need different displays or protocol peers.
  Runner.UseRTTI := False;
  Runner.FailsOnNoAsserts := True;
  var Report := GetEnvironmentVariable('FIRELINUX_DUNITX_XML');
  if Report <> '' then
    Runner.AddLogger(TDUnitXXMLJUnitFileLogger.Create(Report));
  var Results := Runner.Execute;
  for var Item in Results.GetAllTestResults do
    if Item.ResultType = TTestResultType.Pass then
      Writeln('PASS ', Item.Test.FullName)
    else
      Writeln(ErrOutput, 'FAIL ', Item.Test.FullName, ': ', Item.Message);
  if Results.TestCount = 0 then
    Writeln(ErrOutput, 'DUnitX: no tests selected')
  else
    Writeln('DUnitX: ', Results.PassCount, '/', Results.TestCount, ' passed');
  if (Results.TestCount = 0) or not Results.AllPassed or (Results.PassCount <> Results.TestCount) then
    ExitCode := 1;
end;

end.
