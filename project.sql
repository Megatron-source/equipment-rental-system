DROP DATABASE IF EXISTS equipment_rental;
CREATE DATABASE equipment_rental;
USE equipment_rental;

CREATE TABLE Customer (
  CustomerID INT UNSIGNED NOT NULL AUTO_INCREMENT,
  Name VARCHAR(120) NOT NULL,
  Street VARCHAR(150), City VARCHAR(80), State VARCHAR(80), PinCode VARCHAR(10),
  Email VARCHAR(254),
  IDProofType VARCHAR(40) NOT NULL,
  IDProofNumber VARCHAR(80) NOT NULL,
  RegistrationDate DATE NOT NULL,
  PRIMARY KEY (CustomerID),
  UNIQUE KEY uq_customer_idproof (IDProofNumber)
);

CREATE TABLE CustomerPhone (
  CustomerID INT UNSIGNED NOT NULL,
  PhoneNumber VARCHAR(20) NOT NULL,
  PRIMARY KEY (CustomerID, PhoneNumber),
  FOREIGN KEY (CustomerID) REFERENCES Customer(CustomerID) ON DELETE CASCADE
);

CREATE TABLE Employee (
  EmployeeID INT UNSIGNED NOT NULL AUTO_INCREMENT,
  Name VARCHAR(120) NOT NULL,
  Designation VARCHAR(100) NOT NULL,
  ContactNumber VARCHAR(20),
  DateOfJoining DATE NOT NULL,
  PRIMARY KEY (EmployeeID)
);

CREATE TABLE Technician (
  TechnicianID INT UNSIGNED NOT NULL AUTO_INCREMENT,
  Name VARCHAR(120) NOT NULL,
  ContactNumber VARCHAR(20),
  PRIMARY KEY (TechnicianID)
);

CREATE TABLE TechnicianSpecialization (
  TechnicianID INT UNSIGNED NOT NULL,
  Specialization VARCHAR(100) NOT NULL,
  PRIMARY KEY (TechnicianID, Specialization),
  FOREIGN KEY (TechnicianID) REFERENCES Technician(TechnicianID) ON DELETE CASCADE
);

CREATE TABLE EquipmentCategory (
  CategoryID INT UNSIGNED NOT NULL AUTO_INCREMENT,
  CategoryName VARCHAR(100) NOT NULL,
  Description TEXT,
  StandardDailyRate DECIMAL(10,2) NOT NULL CHECK (StandardDailyRate >= 0),
  PRIMARY KEY (CategoryID),
  UNIQUE KEY uq_category_name (CategoryName)
);

CREATE TABLE Branch (
  BranchID INT UNSIGNED NOT NULL AUTO_INCREMENT,
  BranchName VARCHAR(100) NOT NULL,
  Street VARCHAR(150), City VARCHAR(80), State VARCHAR(80), PinCode VARCHAR(10),
  ContactNumber VARCHAR(20),
  PRIMARY KEY (BranchID),
  UNIQUE KEY uq_branch_name (BranchName)
);

CREATE TABLE Supplier (
  SupplierID INT UNSIGNED NOT NULL AUTO_INCREMENT,
  SupplierName VARCHAR(120) NOT NULL,
  ContactNumber VARCHAR(20),
  Street VARCHAR(150), City VARCHAR(80), State VARCHAR(80), PinCode VARCHAR(10),
  PRIMARY KEY (SupplierID)
);

CREATE TABLE Equipment (
  EquipmentID INT UNSIGNED NOT NULL AUTO_INCREMENT,
  EquipmentName VARCHAR(120) NOT NULL,
  ModelNumber VARCHAR(80),
  SerialNumber VARCHAR(100) NOT NULL,
  PurchaseDate DATE NOT NULL,
  PurchasePrice DECIMAL(12,2) NOT NULL CHECK (PurchasePrice >= 0),
  DailyRentalRate DECIMAL(10,2) NOT NULL CHECK (DailyRentalRate >= 0),
  Status ENUM('Available','Rented','Under Maintenance','Retired') NOT NULL DEFAULT 'Available',
  CategoryID INT UNSIGNED NOT NULL,
  BranchID INT UNSIGNED NOT NULL,
  SupplierID INT UNSIGNED NOT NULL,
  PRIMARY KEY (EquipmentID),
  UNIQUE KEY uq_equipment_serial (SerialNumber),
  FOREIGN KEY (CategoryID) REFERENCES EquipmentCategory(CategoryID),
  FOREIGN KEY (BranchID) REFERENCES Branch(BranchID),
  FOREIGN KEY (SupplierID) REFERENCES Supplier(SupplierID)
);

CREATE TABLE RentalAgreement (
  AgreementID INT UNSIGNED NOT NULL AUTO_INCREMENT,
  CustomerID INT UNSIGNED NOT NULL,
  EmployeeID INT UNSIGNED NOT NULL,
  AgreementDate DATE NOT NULL,
  Status ENUM('Active','Closed','Cancelled') NOT NULL DEFAULT 'Active',
  Remarks TEXT,
  PRIMARY KEY (AgreementID),
  FOREIGN KEY (CustomerID) REFERENCES Customer(CustomerID),
  FOREIGN KEY (EmployeeID) REFERENCES Employee(EmployeeID)
);

CREATE TABLE RentalLine (
  RentalLineID INT UNSIGNED NOT NULL AUTO_INCREMENT,
  AgreementID INT UNSIGNED NOT NULL,
  EquipmentID INT UNSIGNED NOT NULL,
  AgreedRate DECIMAL(10,2) NOT NULL CHECK (AgreedRate >= 0),
  IssueDate DATE NOT NULL,
  ExpectedReturnDate DATE NOT NULL,
  ActualReturnDate DATE NULL,
  LineStatus ENUM('Issued','Returned','Overdue') NOT NULL DEFAULT 'Issued',
  ActiveEquipmentID INT UNSIGNED
    GENERATED ALWAYS AS (CASE WHEN LineStatus IN ('Issued','Overdue') THEN EquipmentID ELSE NULL END) STORED,
  PRIMARY KEY (RentalLineID),
  UNIQUE KEY uq_active_equipment (ActiveEquipmentID),
  CHECK (ExpectedReturnDate >= IssueDate),
  CHECK (ActualReturnDate IS NULL OR ActualReturnDate >= IssueDate),
  FOREIGN KEY (AgreementID) REFERENCES RentalAgreement(AgreementID),
  FOREIGN KEY (EquipmentID) REFERENCES Equipment(EquipmentID)
);

CREATE TABLE InspectionReport (
  RentalLineID INT UNSIGNED NOT NULL,
  InspectionType ENUM('Issue','Return') NOT NULL,
  InspectionDate DATE NOT NULL,
  ConditionNotes TEXT,
  DamageFound ENUM('Yes','No') NOT NULL,
  PenaltyAmount DECIMAL(10,2) NOT NULL DEFAULT 0 CHECK (PenaltyAmount >= 0),
  PRIMARY KEY (RentalLineID, InspectionType),
  FOREIGN KEY (RentalLineID) REFERENCES RentalLine(RentalLineID) ON DELETE CASCADE
);

CREATE TABLE MaintenanceRecord (
  MaintenanceID INT UNSIGNED NOT NULL AUTO_INCREMENT,
  EquipmentID INT UNSIGNED NOT NULL,
  TechnicianID INT UNSIGNED NOT NULL,
  MaintenanceDate DATE NOT NULL,
  MaintenanceType ENUM('Preventive','Repair') NOT NULL,
  Description TEXT,
  Cost DECIMAL(12,2) NOT NULL DEFAULT 0 CHECK (Cost >= 0),
  PRIMARY KEY (MaintenanceID),
  FOREIGN KEY (EquipmentID) REFERENCES Equipment(EquipmentID),
  FOREIGN KEY (TechnicianID) REFERENCES Technician(TechnicianID)
);

CREATE TABLE Payment (
  PaymentID INT UNSIGNED NOT NULL AUTO_INCREMENT,
  AgreementID INT UNSIGNED NOT NULL,
  PaymentDate DATE NOT NULL,
  Amount DECIMAL(12,2) NOT NULL CHECK (Amount > 0),
  PaymentMethod VARCHAR(40) NOT NULL,
  PaymentStatus VARCHAR(30) NOT NULL,
  PRIMARY KEY (PaymentID),
  UNIQUE KEY uq_payment_agreement (AgreementID),
  FOREIGN KEY (AgreementID) REFERENCES RentalAgreement(AgreementID)
);
