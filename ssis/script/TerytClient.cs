using System;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Security;
using System.Text;
using System.Xml;

// Klient SOAP uslugi TERYT ws1 (GUS). Bez zaleznosci od SSIS, zeby dalo sie go testowac poza pakietem.
public static class TerytClient
{
    private const string Action = "http://tempuri.org/ITerytWs1/PobierzKatalogTERC";

    /// <summary>Pobiera katalog TERC na podany dzien i zwraca sciezke zapisanego pliku CSV.</summary>
    public static string DownloadTerc(string url, string user, string password, DateTime stateDate, string folder)
    {
        string date = stateDate.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
        byte[] zip = Convert.FromBase64String(Send(url, user, password, date));

        Directory.CreateDirectory(folder);
        string path = Path.Combine(folder, "TERC_" + date + ".csv");
        string temp = path + ".tmp";
        try
        {
            using (var archive = new ZipArchive(new MemoryStream(zip), ZipArchiveMode.Read))
            {
                var csv = archive.Entries.SingleOrDefault(e => e.FullName.EndsWith(".csv", StringComparison.OrdinalIgnoreCase));
                if (csv == null) throw new InvalidDataException("Archiwum z TERYT nie zawiera pliku CSV.");
                using (var source = csv.Open())
                using (var target = File.Create(temp))
                    source.CopyTo(target);
            }
            File.Delete(path);
            File.Move(temp, path);
        }
        finally
        {
            File.Delete(temp);
        }
        return path;
    }

    private static string Send(string url, string user, string password, string date)
    {
        ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
        var request = (HttpWebRequest)WebRequest.Create(url);
        request.Method = "POST";
        request.ContentType = "text/xml; charset=utf-8";
        request.Headers["SOAPAction"] = "\"" + Action + "\"";
        request.Timeout = request.ReadWriteTimeout = 120000;

        byte[] body = Encoding.UTF8.GetBytes(BuildEnvelope(url, user, password, date));
        try
        {
            using (var stream = request.GetRequestStream())
                stream.Write(body, 0, body.Length);

            var xml = new XmlDocument { XmlResolver = null };
            using (var response = request.GetResponse())
            using (var stream = response.GetResponseStream())
                xml.Load(stream);

            XmlNode file = xml.SelectSingleNode("//*[local-name()='plik_zawartosc']");
            if (file == null || file.InnerText.Length == 0)
                throw new InvalidDataException("Odpowiedz TERYT nie zawiera pola plik_zawartosc dla daty " + date + ".");
            return file.InnerText;
        }
        catch (WebException ex)
        {
            string detail = "";
            if (ex.Response != null)
                using (var reader = new StreamReader(ex.Response.GetResponseStream(), Encoding.UTF8))
                    detail = " " + reader.ReadToEnd();
            // Serwer moze odeslac fragment zadania, a ten tekst trafia do bazy i logow.
            if (!string.IsNullOrEmpty(password))
                detail = detail.Replace(SecurityElement.Escape(password), "***").Replace(password, "***");
            throw new InvalidOperationException("TERYT: " + ex.Message + detail);
        }
    }

    private static string BuildEnvelope(string url, string user, string password, string date)
    {
        DateTime now = DateTime.UtcNow;
        const string format = "yyyy-MM-ddTHH:mm:ss.fffZ";
        return
            "<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" xmlns:a=\"http://www.w3.org/2005/08/addressing\"" +
            " xmlns:u=\"http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-utility-1.0.xsd\"><s:Header>" +
            "<a:Action s:mustUnderstand=\"1\">" + Action + "</a:Action>" +
            "<a:MessageID>urn:uuid:" + Guid.NewGuid() + "</a:MessageID>" +
            "<a:ReplyTo><a:Address>http://www.w3.org/2005/08/addressing/anonymous</a:Address></a:ReplyTo>" +
            "<a:To s:mustUnderstand=\"1\">" + SecurityElement.Escape(url) + "</a:To>" +
            "<o:Security s:mustUnderstand=\"1\" xmlns:o=\"http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-secext-1.0.xsd\">" +
            "<u:Timestamp u:Id=\"_0\"><u:Created>" + now.ToString(format, CultureInfo.InvariantCulture) + "</u:Created>" +
            "<u:Expires>" + now.AddMinutes(5).ToString(format, CultureInfo.InvariantCulture) + "</u:Expires></u:Timestamp>" +
            "<o:UsernameToken u:Id=\"_1\"><o:Username>" + SecurityElement.Escape(user) + "</o:Username>" +
            "<o:Password Type=\"http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-username-token-profile-1.0#PasswordText\">" +
            SecurityElement.Escape(password) + "</o:Password></o:UsernameToken></o:Security></s:Header>" +
            "<s:Body><PobierzKatalogTERC xmlns=\"http://tempuri.org/\"><DataStanu>" + date + "T00:00:00</DataStanu></PobierzKatalogTERC></s:Body></s:Envelope>";
    }
}
