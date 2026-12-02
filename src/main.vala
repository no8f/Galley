int main (string[] args) {
    Environment.set_application_name ("Galley");
    GtkSource.init ();
    Spelling.init ();
    Pps.init ();

    var app = new Galley.Application ();
    int status = app.run (args);

    Pps.shutdown ();
    return status;
}
