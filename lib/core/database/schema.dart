/// All SQL that creates the database. Bump [version] and add an entry to
/// [AppDatabase.migrations] whenever you change a table.
class Schema {
  Schema._();

  static const int version = 1;

  static const List<String> createStatements = [
    '''
    CREATE TABLE imports (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      source_name TEXT NOT NULL,
      source_type TEXT NOT NULL
        CHECK (source_type IN ('xlsx', 'csv', 'google_sheet')),
      imported_at INTEGER NOT NULL,
      total_rows INTEGER NOT NULL,
      imported_count INTEGER NOT NULL,
      duplicate_in_file_count INTEGER NOT NULL,
      duplicate_in_db_count INTEGER NOT NULL,
      invalid_count INTEGER NOT NULL
    )
    ''',
    '''
    CREATE TABLE templates (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      body TEXT NOT NULL,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )
    ''',
    '''
    CREATE TABLE contacts (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      store_name TEXT NOT NULL,
      phone_raw TEXT NOT NULL,
      phone_normalized TEXT NOT NULL
        CHECK (phone_normalized NOT GLOB '*[^0-9]*'
               AND length(phone_normalized) BETWEEN 8 AND 15),
      phone_country TEXT,
      business_url TEXT,
      contact_person_url TEXT,
      status TEXT NOT NULL DEFAULT 'not_contacted'
        CHECK (status IN ('not_contacted', 'contacted', 'contact_failed')),
      note_text TEXT,
      note_category TEXT
        CHECK (note_category IS NULL
               OR note_category IN ('green', 'light_green', 'orange', 'red')),
      imported_at INTEGER NOT NULL,
      last_contacted_at INTEGER,
      last_template_id INTEGER REFERENCES templates(id) ON DELETE SET NULL,
      import_id INTEGER REFERENCES imports(id) ON DELETE SET NULL,
      metadata TEXT
    )
    ''',
    'CREATE UNIQUE INDEX idx_contacts_phone ON contacts(phone_normalized)',
    'CREATE INDEX idx_contacts_status ON contacts(status)',
    'CREATE INDEX idx_contacts_note_category ON contacts(note_category)',
    '''
    CREATE TABLE note_history (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      contact_id INTEGER NOT NULL REFERENCES contacts(id) ON DELETE CASCADE,
      note_text TEXT,
      note_category TEXT,
      created_at INTEGER NOT NULL
    )
    ''',
    'CREATE INDEX idx_note_history_contact ON note_history(contact_id)',
    '''
    CREATE TABLE send_batches (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      template_id INTEGER REFERENCES templates(id) ON DELETE SET NULL,
      status TEXT NOT NULL DEFAULT 'running'
        CHECK (status IN ('running', 'finished', 'stopped')),
      created_at INTEGER NOT NULL,
      finished_at INTEGER
    )
    ''',
    '''
    CREATE TABLE send_attempts (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      batch_id INTEGER REFERENCES send_batches(id) ON DELETE SET NULL,
      contact_id INTEGER NOT NULL REFERENCES contacts(id) ON DELETE CASCADE,
      template_id INTEGER REFERENCES templates(id) ON DELETE SET NULL,
      message_text TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'sending', 'sent', 'failed', 'unconfirmed')),
      reason TEXT,
      created_at INTEGER NOT NULL,
      finished_at INTEGER
    )
    ''',
    'CREATE INDEX idx_attempts_contact ON send_attempts(contact_id)',
    'CREATE INDEX idx_attempts_batch ON send_attempts(batch_id)',
    '''
    CREATE TABLE replies (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      contact_id INTEGER NOT NULL REFERENCES contacts(id) ON DELETE CASCADE,
      text TEXT NOT NULL,
      received_at INTEGER NOT NULL,
      saved_at INTEGER NOT NULL,
      UNIQUE (contact_id, received_at, text)
    )
    ''',
  ];
}