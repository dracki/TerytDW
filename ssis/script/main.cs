using System;

// Script Component (Transformation): Input0 = zlecenia do pobrania, jeden plik na wiersz.
[Microsoft.SqlServer.Dts.Pipeline.SSISScriptComponentEntryPointAttribute]
public class ScriptMain : UserComponent
{
    public override void Input0_ProcessInputRow(Input0Buffer Row)
    {
        try
        {
            Row.FilePath = TerytClient.DownloadTerc(
                Variables.TerytUrl, Variables.TerytUser, Variables.TerytPassword,
                Row.StateDate, Variables.DownloadFolder);
            Row.Status = "Downloaded";
            Row.ErrorMessage_IsNull = true;
        }
        catch (Exception ex)
        {
            // Blad jednego zlecenia nie przerywa pozostalych. Trafia do etl.DownloadRequest.
            Row.FilePath_IsNull = true;
            Row.Status = "Error";
            Row.ErrorMessage = ex.Message.Length > 1000 ? ex.Message.Substring(0, 1000) : ex.Message;
        }
    }
}
